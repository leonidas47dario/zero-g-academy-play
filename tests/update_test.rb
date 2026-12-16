# Tests that a downloaded copy of the game updates itself, on a Mac (live/update.sh) or on Windows
# (live/windows/update.ps1). Serves the built site from this computer. Standard library only.
#
#   ruby tests/update_test.rb SITE_DIR      (dist/site here, or the root of the public repository)
require 'socket'
require 'fileutils'
require 'tmpdir'
require 'digest'
require 'rbconfig'

SITE = File.expand_path(ARGV[0] || abort('usage: ruby tests/update_test.rb SITE_DIR'))
WIN = RbConfig::CONFIG['host_os'] =~ /mswin|mingw/
ZIP = File.binread(File.join(SITE, 'zero-g-academy.zip'))
NEW = File.read(File.join(SITE, 'update.txt'))
VERSION = NEW.split.first
$files = {}
$fail = 0

tcp = TCPServer.new('127.0.0.1', 0)
PORT = tcp.addr[1]
Thread.new do
  loop do
    Thread.new(tcp.accept) do |c|
      path = c.gets.to_s.split[1].to_s.split('?').first
      nil until ["\r\n", nil].include?(c.gets)
      body = $files[path]
      c.write "HTTP/1.1 #{body ? '200 OK' : '404 Not Found'}\r\nContent-Length: #{body.to_s.bytesize}\r\nContent-Type: #{path.to_s.end_with?('.txt') ? 'text/plain' : 'application/zip'}\r\nConnection: close\r\n\r\n"
      c.write body if body
      c.close
    rescue StandardError
      nil
    end
  end
end

def check(name, ok)
  puts "#{ok ? 'PASS' : 'FAIL'}  #{name}"
  $fail += 1 unless ok
end

def unzip(to)
  zip = File.join(SITE, 'zero-g-academy.zip')
  ok = WIN ? system({ 'PSModulePath' => nil }, 'powershell.exe', '-NoProfile', '-Command', "Expand-Archive -LiteralPath '#{zip}' -DestinationPath '#{to}'") : system('/usr/bin/unzip', '-q', zip, '-d', to)
  abort 'could not unpack the download' unless ok
  File.join(to, 'zero-g-academy')
end

# An installed copy that looks old, with a file of the player's own in it
def with_old_copy(version: '000000000000')
  Dir.mktmpdir('zga update ') do |d| # a space in the path, as in many real folders
    kit = unzip(d)
    version ? File.write(File.join(kit, 'version.txt'), "#{version}\n") : File.delete(File.join(kit, 'version.txt'))
    File.write(File.join(kit, 'app', 'index.html'), 'old game')
    File.write(File.join(kit, 'mine.txt'), 'mine')
    yield kit
  end
end

def update(kit, env = {})
  env = { 'ZGA_SITE' => "http://127.0.0.1:#{PORT}", 'ZGA_NO_UPDATE' => nil, 'ZGA_UPDATED' => nil }.merge(env)
  if WIN
    system(env, 'powershell.exe', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', File.join(kit, 'live', 'windows', 'update.ps1'))
  else
    system(env, '/bin/sh', File.join(kit, 'live', 'update.sh'))
  end
  $?.exitstatus
end

def old?(kit) File.read(File.join(kit, 'app', 'index.html')) == 'old game' end

good = { '/update.txt' => NEW, '/zero-g-academy.zip' => ZIP }
$files = good
with_old_copy do |kit|
  check 'an older copy updates', update(kit) == 10
  check 'the game files are the new ones', !old?(kit)
  check 'the copy knows its new version', File.read(File.join(kit, 'version.txt')).strip == VERSION
  check "the player's own file is still there", File.read(File.join(kit, 'mine.txt')) == 'mine'
  check 'the next start changes nothing', update(kit) == 0
  check 'nothing is left behind', Dir.children(kit).none? { |n| n.start_with?('.update') }
end

unless WIN
  with_old_copy do |kit|
    out = IO.popen([{ 'ZGA_SITE' => "http://127.0.0.1:#{PORT}", 'ZGA_NO_UPDATE' => nil, 'ZGA_UPDATED' => nil }, '/bin/sh', File.join(kit, 'Start Zero-G Academy (Mac).command'), '--yes', '--check', { err: %i[child out] }], &:read)
    check 'the launcher updates, then carries on as the new version', $?.success? && out.include?('Updated.') && out.include?('Ready for Live Mode') && !old?(kit)
  end
end

with_old_copy do |kit|
  $files = good.merge('/zero-g-academy.zip' => ZIP + 'x')
  check 'a download that does not match is not installed', update(kit) == 0 && old?(kit)
  $files = good.merge('/update.txt' => '<html>sign in to the wifi</html>')
  check 'a wifi sign-in page instead of update.txt is ignored', update(kit) == 0 && old?(kit)
  $files = { '/update.txt' => NEW }
  check 'a missing zip is survived', update(kit) == 0 && old?(kit)
  $files = {}
  check 'a site that is down is survived', update(kit) == 0 && old?(kit)
  $files = good
  check 'ZGA_NO_UPDATE skips the update', update(kit, 'ZGA_NO_UPDATE' => '1') == 0 && old?(kit)
end

with_old_copy(version: nil) do |kit|
  check 'a folder without version.txt (the source code) is never touched', update(kit) == 0 && old?(kit)
end

puts
puts $fail.zero? ? 'ALL PASSED' : "#{$fail} FAILED"
exit($fail.zero? ? 0 : 1)
