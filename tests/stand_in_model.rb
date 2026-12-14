# A stand-in for the model API, so the real Claude Code can be tested without an account or a plan.
# Every message gets the same short answer. Usage: ruby tests/stand_in_model.rb PORT
require 'socket'
require 'json'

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
      model = (JSON.parse(body)['model'] rescue 'stand-in')
      ev = ->(t, d) { c.write "event: #{t}\ndata: #{JSON.generate(d.merge(type: t))}\n\n" }
      c.write "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nConnection: close\r\n\r\n"
      ev.('message_start', message: { id: "msg_#{rand(1e9).to_i}", type: 'message', role: 'assistant', model: model, content: [], stop_reason: nil, stop_sequence: nil, usage: { input_tokens: 900, output_tokens: 1 } })
      ev.('content_block_start', index: 0, content_block: { type: 'text', text: '' })
      ev.('content_block_delta', index: 0, delta: { type: 'text_delta', text: 'Hello from the stand-in model.' })
      ev.('content_block_stop', index: 0)
      ev.('message_delta', delta: { stop_reason: 'end_turn', stop_sequence: nil }, usage: { output_tokens: 8 })
      ev.('message_stop', {})
    rescue StandardError
      nil
    ensure
      c.close rescue nil
    end
  end
end
