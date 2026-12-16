# Tests a running Live Mode server the way the game's page uses it: on a Mac (live/server.rb) or on Windows
# (live/windows/server.cs). Standard library only.
#
#   ruby tests/kit_test.rb LINK PRACTICE_HOME
#
# LINK is the link the server printed. PRACTICE_HOME is its --folder. Start the server with the stand-in model
# (tests/stand_in_model.rb) in ANTHROPIC_BASE_URL and any ANTHROPIC_AUTH_TOKEN, so `claude` answers without an account.
require 'socket'
require 'json'
require 'uri'
require 'net/http'
require 'securerandom'
require 'base64'
require 'timeout'

LINK = ARGV[0] or abort 'usage: ruby tests/kit_test.rb LINK PRACTICE_HOME'
HOMEDIR = ARGV[1] or abort 'usage: ruby tests/kit_test.rb LINK PRACTICE_HOME'
U = URI(LINK)
HOST = "127.0.0.1:#{U.port}"
WORKDIR = File.join(HOMEDIR, 'orbit-outfitters')
$fail = 0

def check(name, ok, info = nil)
  puts "#{ok ? 'PASS' : 'FAIL'}  #{name}#{ok || info.nil? ? '' : "\n      #{info.to_s[0, 600].gsub("\n", "\n      ")}"}"
  $stdout.flush
  $fail += 1 unless ok
  ok
end

def http(verb, path, body: nil, head: {})
  Net::HTTP.start('127.0.0.1', U.port, nil, nil, nil, nil, read_timeout: 30) do |h|
    req = (verb == 'GET' ? Net::HTTP::Get : Net::HTTP::Post).new(path)
    head.each { |k, v| req[k] = v }
    if body
      req.body = body.is_a?(String) ? body : JSON.generate(body)
      req['content-type'] = 'application/json'
    end
    h.request(req)
  end
end

# ---------------------------------------------------------------- a small WebSocket client
class WS
  attr_reader :screen, :msgs

  def initialize(path, cookie)
    @s = TCPSocket.new('127.0.0.1', U.port)
    key = Base64.strict_encode64(SecureRandom.bytes(16))
    @s.write("GET #{path} HTTP/1.1\r\nHost: #{HOST}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: #{key}\r\nSec-WebSocket-Version: 13\r\n" \
             "Origin: http://#{HOST}\r\nCookie: #{cookie}\r\n\r\n")
    @status = @s.gets
    while (l = @s.gets) && l != "\r\n"; end
    @screen = +''.b
    @msgs = []
    @lock = Mutex.new
    @reader = Thread.new { read_loop } if open?
  end

  def open?() @status.to_s.include?('101') end

  def read_loop
    loop do
      h = @s.read(2) or break
      b0, b1 = h.unpack('CC')
      len = b1 & 0x7f
      len = @s.read(2).unpack1('n') if len == 126
      len = @s.read(8).unpack1('Q>') if len == 127
      data = len.zero? ? ''.b : @s.read(len)
      op = b0 & 0x0f
      break if op == 8
      @lock.synchronize { op == 2 ? @screen << data : @msgs << JSON.parse(data.force_encoding('UTF-8')) }
    end
  rescue StandardError
    nil
  end

  def send_frame(op, data)
    data = data.b
    mask = SecureRandom.bytes(4).bytes
    head = [0x80 | op].pack('C')
    head += data.bytesize < 126 ? [0x80 | data.bytesize].pack('C') : [0x80 | 126, data.bytesize].pack('Cn')
    @s.write(head + mask.pack('C*') + data.bytes.each_with_index.map { |c, i| c ^ mask[i & 3] }.pack('C*'))
  end

  def type(text) send_frame(2, text) end
  def json(obj) send_frame(1, JSON.generate(obj)) end
  def close() send_frame(8, [1000].pack('n')) rescue nil; @s.close rescue nil end

  # The screen as text: colours and cursor moves removed
  def text
    @lock.synchronize { @screen.dup }.force_encoding('UTF-8').scrub('?').gsub(/\e\][^\a\e]*(\a|\e\\)/, '').gsub(/\e\[[0-9;?<>=!]*[ -\/]*[@-~]/, ' ').gsub(/\e[()][A-Z0-9]|\e[=>78]/, '')
  end

  def since(mark) text[mark..-1] || '' end
  def mark() text.size end
  def wait(secs = 20)
    Timeout.timeout(secs) { sleep 0.2 until (r = yield); r }
  rescue Timeout::Error
    nil
  end
  def hooks() @lock.synchronize { @msgs.select { |m| m['t'] == 'hook' }.map { |m| m['e'] } } end
  def of(t) @lock.synchronize { @msgs.select { |m| m['t'] == t } } end
end

# ---------------------------------------------------------------- the page and its key
r = http('GET', U.request_uri)
cookie = r['set-cookie'].to_s[/zga\d+=\h+/]
check('the link opens the game and sets its cookie', r.code == '302' && cookie, r.code)
C = { 'Cookie' => cookie.to_s }
r = http('GET', '/', head: C)
check('the game page loads', r.code == '200' && r.body.include?('Zero-G Academy'), r.code)
check('the terminal library loads', http('GET', '/vendor/xterm.js', head: C).code == '200')
check('a request without the key is refused', http('GET', '/api/state').code == '403')
check('another host name is refused', http('GET', '/', head: C.merge('Host' => 'evil.example:80')).code == '403')
check('hook events need their own key', http('POST', '/hook', body: { a: 1 }).code == '403')

state = JSON.parse(http('GET', '/api/state', head: C).body)
WIN = state['os'] == 'windows'
check('state: Live Mode, ' + state['os'].to_s, state['live'] == true && %w[mac windows].include?(state['os']), state)
check('state: Claude Code found ' + state.dig('claude', 'version').to_s, state.dig('claude', 'found') == true, state)
check('state: git ' + state['git'].to_s, state.key?('git'), state)

# ---------------------------------------------------------------- the practice folder
PROG = WIN ? 'price.ps1' : 'price.rb'
RUN = WIN ? '.\\price.ps1' : 'ruby price.rb'
CODE = WIN ? <<~PS : <<~RB
  # Price calculator for the web shop
  param([string]$name, [int]$count)
  $PRICES = @{ "Trail Pack 40L" = 89; "Hiking Poles" = 32; "Summit Tent" = 240 }
  $total = $PRICES[$name] * $count
  if ($count -ge 10) { $total -= $total * 0.10 }
  Write-Output ("{0} x {1}: `${2}" -f $count, $name, $total.ToString("0.00", [cultureinfo]::InvariantCulture))
PS
  # Price calculator for the web shop
  PRICES = { "Trail Pack 40L" => 89, "Hiking Poles" => 32, "Summit Tent" => 240 }
  name, count = ARGV[0], ARGV[1].to_i
  total = PRICES.fetch(name) * count
  total -= total * 0.10 if count >= 10
  puts "\#{count} x \#{name}: $\#{'%.2f' % total}"
RB
online = File.join(HOMEDIR, 'web-shop-online.git')
r = http('POST', '/api/mission', head: C, body: { id: '7.2', files: { PROG => CODE, 'README.md' => "# Web shop tools\n" }, setup: ['shop'] })
check('mission 7.2 sets up its files', r.code == '200' && File.file?(File.join(WORKDIR, PROG)), r.body)
if state['git']
  check('7.2: the folder is a git project', File.directory?(File.join(WORKDIR, '.git')))
  check('7.2: the online copy exists, with customers.csv in the last saved version', File.directory?(online) && File.file?(File.join(WORKDIR, 'customers.csv')))
end
settings = JSON.parse(File.read(File.join(WORKDIR, '.claude', 'settings.local.json')))
check('the hooks report to this server', settings.dig('hooks', 'Stop', 0, 'hooks', 0, 'url').to_s.include?("127.0.0.1:#{U.port}/hook") && settings.dig('statusLine', 'command').to_s =~ /curl/, settings['statusLine'])
File.write(File.join(WORKDIR, 'mine.txt'), "something the player made\n")
r = http('POST', '/api/mission', head: C, body: { id: '4.5', files: { 'store-plan.md' => "# Plan\n" }, setup: ['ideas'] })
check('the next mission starts clean', r.code == '200' && !File.exist?(File.join(WORKDIR, PROG)) && File.file?(File.join(WORKDIR, 'store-plan.md')), r.body)
check('what the player made moved to the archive', Dir.glob(File.join(HOMEDIR.tr('\\', '/'), 'archive', '*', 'mine.txt')).any?)
check('the online copy is gone again', !File.exist?(online))
check('a second folder for /add-dir exists', File.file?(File.join(HOMEDIR, 'store-ideas', 'window-1.txt')))
check('a file name outside the folder is refused', http('POST', '/api/put', head: C, body: { files: { '../x.txt' => 'no' } }).code == '409')
http('POST', '/api/mission', head: C, body: { id: '7.3', files: { PROG => CODE, 'README.md' => "# Web shop tools\n" }, setup: [] })

# ---------------------------------------------------------------- the practice help desk (an MCP server)
r = http('POST', '/mcp', body: { jsonrpc: '2.0', id: 1, method: 'tools/list' })
check('the help desk lists its tools', r.code == '200' && JSON.parse(r.body).dig('result', 'tools').map { |t| t['name'] } == %w[list_tickets close_tickets], r.body)
check('a web page cannot reach the help desk', http('POST', '/mcp', body: { jsonrpc: '2.0', id: 1, method: 'tools/list' }, head: { 'Origin' => 'https://evil.example' }).code == '403')

# ---------------------------------------------------------------- the terminal
ws = WS.new('/api/live?cols=110&rows=32', cookie)
check('the terminal connects', ws.open?)
prompt = WIN ? /PS [A-Z]:\\.*orbit-outfitters>/i : /orbit-outfitters.*[%$#]/
check('your own shell starts in the practice folder', ws.wait(30) { ws.text =~ prompt }, ws.text[-400..-1])
check('the page hears about the files', ws.wait(10) { ws.of('files').any? { |m| (m['all'] || []).include?(PROG) } }, ws.of('files').last)
sleep 1
check('the server sees that the shell is waiting', JSON.parse(http('GET', '/api/shell', head: C).body)['idle'] == true)

m = ws.mark
ws.type(%(#{RUN} "Hiking Poles" 10\r))
check("the shop program runs: #{RUN}", ws.wait(30) { ws.since(m).include?('10 x Hiking Poles: $288.00') }, ws.since(m).to_s.chars.last(500).join)

m = ws.mark
ws.type(%(echo "\u00e9t\u00e9 ok" > made.txt\r))
check('a file written in the terminal reaches the page as text', ws.wait(15) { ws.of('files').any? { |x| x.dig('files', 'made.txt').to_s.include?('été ok') } }, ws.of('files').last.inspect[0, 400])

# One prompt through the real claude, in one-shot mode: Claude Code's hooks must reach the page.
m = ws.mark
before = ws.hooks.size
ws.type(%(claude -p "Say hello"\r))
check('claude -p answers (stand-in model)', ws.wait(90) { ws.since(m).include?('Hello from the stand-in model') }, ws.since(m).to_s.chars.last(800).join)
names = -> { ws.hooks[before..-1].map { |e| e['hook_event_name'] } }
check('hooks arrive: SessionStart, UserPromptSubmit, Stop', ws.wait(20) { (%w[SessionStart UserPromptSubmit Stop] - names.call).empty? }, names.call)
e = ws.hooks.find { |x| x['hook_event_name'] == 'UserPromptSubmit' } || {}
check('hook paths use forward slashes', e['cwd'].to_s.include?('/') && !e['cwd'].to_s.include?('\\'), e['cwd'])

# The full-screen Claude Code: it must draw in this terminal, its status line must reach the page, and a prompt must work.
m = ws.mark
ws.type("claude\r")
last = Time.now - 10
went_down = false
m2 = m
ready = ws.wait(90) do
  plain = ->(x) { x.to_s.gsub(/\e\[[0-9;?]*[A-Za-z]/, ' ') } # Windows' console moves the cursor instead of writing spaces
  t = plain.(ws.since(m).chars.last(8000).join)
  # a question on screen (trust this folder, pick a theme, press Enter): answer it with Enter, again if it stays
  if t =~ /trust (this|the files in this) folder|Quick safety check|Accessing workspace|Choose the text style|Dark mode|Press Enter to continue|Security notes|Syntax theme/i && Time.now - last > 2
    last = Time.now
    # with hooks in the folder, Claude Code starts on "No, exit": the game tells players to press the down arrow too
    # (Windows' console only repaints what changed, so remember the down arrow rather than reread it)
    pick = plain.(ws.since(m2)).scan(/[❯›>]\s*(No, exit|Yes, I trust)/).flatten.last
    if pick == 'No, exit' && !went_down then ws.type("\e[B"); went_down = true
    else ws.type("\r"); went_down = false; m2 = ws.mark
    end
  end
  ws.of('status').any?
end
File.write(ENV['ZGA_SCREEN'], ws.since(m)) if ENV['ZGA_SCREEN']
check('full-screen claude starts and its status line reaches the page', ready, ws.since(m).to_s.chars.last(1200).join)
check('the server sees that claude is in front', JSON.parse(http('GET', '/api/shell', head: C).body)['idle'] == false)
if ready
  sleep 1.5
  stops = ws.hooks.count { |x| x['hook_event_name'] == 'Stop' }
  ws.type('Say hello again')
  sleep 0.5
  ws.type("\r")
  check('a prompt in full-screen claude: answer and Stop hook', ws.wait(90) { ws.hooks.count { |x| x['hook_event_name'] == 'Stop' } > stops }, ws.since(m).to_s.chars.last(800).join)
end
ws.json(t: 'size', cols: 120, rows: 34) # the page resizes the terminal
sleep 0.5
ws.type("\x03"); sleep 0.6; ws.type("\x03")
check('claude exits and your shell is back', ws.wait(30) { JSON.parse(http('GET', '/api/shell', head: C).body)['idle'] == true })
ws.close
sleep 1

# ---------------------------------------------------------------- Free Mode: a folder of the player's own
require 'tmpdir'
check('Free Mode: the state says it is there', state['free'] == true, state)
check('Free Mode: the whole disk is refused', http('POST', '/api/free', head: C, body: { dir: WIN ? 'C:\\' : '/' }).code == '409')
check('Free Mode: the whole home folder is refused', http('POST', '/api/free', head: C, body: { dir: '~' }).code == '409')
check('Free Mode: the game\'s own folder is refused', http('POST', '/api/free', head: C, body: { dir: WORKDIR }).code == '409')
check('Free Mode: a path that is not whole is refused', http('POST', '/api/free', head: C, body: { dir: 'Documents' }).code == '409')
Dir.mktmpdir('zga-free-') do |own|
  File.write(File.join(own, 'notes.txt'), "my own notes\n")
  r = http('POST', '/api/free', head: C, body: { dir: own, continue: false })
  j = JSON.parse(r.body) rescue {}
  check('Free Mode: a folder of your own opens', r.code == '200' && j['launch'].to_s.start_with?('claude --settings '), r.body)
  sfile = j['launch'].to_s[/--settings '(.+)'\z/, 1].to_s.gsub("''", "'")
  fs = (JSON.parse(File.read(sfile)) rescue {})
  check('Free Mode: its settings only wire the arena', fs.keys.sort == %w[$schema hooks statusLine] && fs.dig('hooks', 'Stop', 0, 'hooks', 0, 'url').to_s.include?("127.0.0.1:#{U.port}/hook"), fs.keys)
  check('Free Mode: the game writes nothing into your folder', Dir.children(own) == ['notes.txt'], Dir.children(own))
  fw = WS.new('/api/live?cols=110&rows=32', cookie)
  check('Free Mode: the terminal connects', fw.open?)
  check('Free Mode: your shell starts in your folder', fw.wait(30) { fw.text.include?(File.basename(own)) }, fw.text[-400..-1])
  check('Free Mode: the page hears about your files', fw.wait(10) { fw.of('files').any? { |m| (m['all'] || []) == ['notes.txt'] } }, fw.of('files').last)
  fw.close
  sleep 1
  r = http('POST', '/api/mission', head: C, body: { id: '1.1', files: { 'sales_q3.csv' => "a,b\n" }, setup: [] })
  check('Free Mode: a mission afterwards uses the practice folder again', r.code == '200' && File.file?(File.join(WORKDIR, 'sales_q3.csv')) && Dir.children(own) == ['notes.txt'], r.body)
end

puts
puts $fail.zero? ? 'ALL PASSED' : "#{$fail} FAILED"
exit($fail.zero? ? 0 : 1)
