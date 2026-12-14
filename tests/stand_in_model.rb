# A stand-in for the model API, so the real Claude Code can be tested without an account or a plan.
# Every message gets the same short answer. Usage: ruby tests/stand_in_model.rb PORT
require 'socket'
require 'json'

# "Add this to CLAUDE.md: RULE" makes it act like a model that edits: Read CLAUDE.md, then Edit it (which asks permission
# in manual mode), then answer. This replays mission 2.3 the way a real model plays it.
def edit_claude_md(req)
  return nil unless (req['tools'] || []).any? { |t| t['name'] == 'Edit' }
  msgs = req['messages'] || []
  text = ->(m) { Array(m['content']).map { |b| b.is_a?(Hash) ? b['text'].to_s : b.to_s }.join(' ') }
  ask = msgs.reverse.find { |m| m['role'] == 'user' && text.(m) =~ /add this to CLAUDE\.md:/i } or return nil
  rule = text.(ask)[/add this to CLAUDE\.md:\s*([^\n<]+)/i, 1].to_s.strip.sub(/\A./, &:upcase)
  sys = Array(req['system']).map { |b| b.is_a?(Hash) ? b['text'].to_s : b.to_s }.join("\n")
  cwd = (sys + "\n" + msgs.map { |m| text.(m) }.join("\n"))[/working directory:\s*(\S+)/i, 1] or return nil
  file = File.join(cwd, 'CLAUDE.md')
  after = msgs[msgs.index(ask) + 1..-1].to_a.map(&:to_json).join
  return ['Read', { file_path: file }] unless after.include?('"name":"Read"')
  return nil if after.include?('"name":"Edit"') # edited (or refused): answer in words
  last = File.read(file).lines.map(&:chomp).reject(&:empty?).last.to_s
  ['Edit', { file_path: file, old_string: last, new_string: "#{last}\n- #{rule}" }]
end

srv = TCPServer.new('127.0.0.1', Integer(ARGV[0] || 4555))
$stdout.puts "stand-in model on #{srv.addr[1]}"; $stdout.flush
loop do
  Thread.new(srv.accept) do |c|
    begin
      line = c.gets or next
      head = {}
      while (l = c.gets) && l != "\r\n"
        k, v = l.chomp.split(': ', 2)
        head[k.to_s.downcase] = v
      end
      body = head['content-length'] ? c.read(head['content-length'].to_i) : ''
      if !line.start_with?('POST /v1/messages') || line.include?('count_tokens')
        c.write "HTTP/1.1 404 Not Found\r\nContent-Length: 2\r\nContent-Type: application/json\r\nConnection: close\r\n\r\n{}"
        next
      end
      req = (JSON.parse(body) rescue {})
      File.write(ENV['ZGA_MODEL_LOG'], body) if ENV['ZGA_MODEL_LOG'] && (req['tools'] || []).any?
      model = req['model'] || 'stand-in'
      tool = edit_claude_md(req) # nil: just answer
      ev = ->(t, d) { c.write "event: #{t}\ndata: #{JSON.generate(d.merge(type: t))}\n\n" }
      c.write "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nConnection: close\r\n\r\n"
      ev.('message_start', message: { id: "msg_#{rand(1e9).to_i}", type: 'message', role: 'assistant', model: model, content: [], stop_reason: nil, stop_sequence: nil, usage: { input_tokens: 900, output_tokens: 1 } })
      if tool
        ev.('content_block_start', index: 0, content_block: { type: 'tool_use', id: "toolu_#{rand(1e12).to_i}", name: tool[0], input: {} })
        ev.('content_block_delta', index: 0, delta: { type: 'input_json_delta', partial_json: JSON.generate(tool[1]) })
        ev.('content_block_stop', index: 0)
        ev.('message_delta', delta: { stop_reason: 'tool_use', stop_sequence: nil }, usage: { output_tokens: 30 })
      else
        ev.('content_block_start', index: 0, content_block: { type: 'text', text: '' })
        ev.('content_block_delta', index: 0, delta: { type: 'text_delta', text: 'Hello from the stand-in model.' })
        ev.('content_block_stop', index: 0)
        ev.('message_delta', delta: { stop_reason: 'end_turn', stop_sequence: nil }, usage: { output_tokens: 8 })
      end
      ev.('message_stop', {})
    rescue StandardError
      nil
    ensure
      c.close rescue nil
    end
  end
end
