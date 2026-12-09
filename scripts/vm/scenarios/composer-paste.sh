#!/usr/bin/env bash
# Sourced by scripts/vm/check.sh: defines scenario_open and scenario_read for a chat composer.

if [[ "${1:-}" == "--help" ]]; then
  cat <<'HELP'
Usage: source scripts/vm/scenarios/composer-paste.sh (from scripts/vm/check.sh)

Opens .agents/skills/verify-openvocally/composer.html in Safari from a Perl server on the
guest's loopback. The page stands in for a chat composer that takes text and images, like an
AI agent's input: its paste handler posts one JSON line per paste with every clipboard type,
each file's name, type and size, and the text, and shows image thumbnails. The server appends
each line to /tmp/ov/pasted.txt.
HELP
  exit 0
fi

scenario_app=Safari
scenario_bundle=com.apple.Safari

scenario_open() {
  vm_ssh_in "cat >/tmp/ov/composer.html" <.agents/skills/verify-openvocally/composer.html
  vm_ssh_in "cat >/tmp/ov/server.pl" <<'PERL'
use strict;
use IO::Socket::INET;
open(my $in, "<", "/tmp/ov/composer.html") or die $!;
my $page = do { local $/; <$in> };
close($in);
my $server = IO::Socket::INET->new(LocalAddr => "127.0.0.1", LocalPort => 8765, Listen => 5, ReuseAddr => 1) or die $!;
open(my $touch, ">", "/tmp/ov/pasted.txt") or die $!;
close($touch);
while (my $client = $server->accept) {
  my ($head, $length) = ("", 0);
  while (my $line = <$client>) {
    $head .= $line;
    $length = $1 if $line =~ /^Content-Length:\s*(\d+)/i;
    last if $line eq "\r\n";
  }
  if ($head =~ /^POST/) {
    read($client, my $body, $length);
    open(my $out, ">>", "/tmp/ov/pasted.txt") or die $!;
    print $out "$body\n";
    close($out);
    print $client "HTTP/1.1 204 No Content\r\nConnection: close\r\n\r\n";
  } else {
    print STDERR "served\n";
    print $client "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: " . length($page) . "\r\nConnection: close\r\n\r\n$page";
  }
  close($client);
}
PERL
  vm_ssh "(nohup perl /tmp/ov/server.pl >/tmp/ov/server.log 2>&1 &) && sleep 1 &&
    open -a Safari http://127.0.0.1:8765/ &&
    for i in \$(seq 1 60); do grep -q served /tmp/ov/server.log && break; sleep 0.5; done &&
    sleep 3 && pgrep -x Safari | head -1"
}

scenario_read() {
  vm_ssh cat /tmp/ov/pasted.txt
}
