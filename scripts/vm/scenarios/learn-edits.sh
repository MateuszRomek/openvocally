#!/usr/bin/env bash
# Sourced by scripts/vm/check.sh: fixes words in Safari and checks what EditLearner makes of it.

if [[ "${1:-}" == "--help" ]]; then
  cat <<'HELP'
Usage: source scripts/vm/scenarios/learn-edits.sh (from scripts/vm/check.sh)

Runs the Debug app with -editLearner, which starts an EditLearner and pastes on command. The
fixes are real keys from the VM's VNC server. The steps, each on a page or an app of its own:

  fix      a word fixed in a contenteditable is offered at its place, next to the page's own
           getBoundingClientRect, and Add saves it
  several  three words fixed one after the other are each offered at their pause, and the first two return
  sent     a fix followed at once by Return, which empties the field, is still offered
  control  the same fix in <input type=text> is offered
  password the same keys in <input type=password> give nothing
  left     a switch to TextEdit and back ends the watch: no offer, no AXObserver
  stopped  after stop no AXObserver and no thread is left, and a fix gives nothing
  killed   Safari is killed while it is watched: no AXObserver is left
  hung     Safari is suspended while it is watched: stop still returns
  woken    an app that names no focused field (scripts/vm/guest/sleeping-app.swift) is woken by a
           dictation, read, and put back by stop, and the next time by quitting

Observers and threads are counted from outside the app, with heap and sample. Evidence:
events.jsonl (the harness), page.jsonl (the page), counts.txt, woken.txt, offer.png and woken.png.
HELP
  exit 0
fi

scenario_app=Safari
scenario_bundle=com.apple.Safari
learn=/tmp/ov/learn
learn_url=http://127.0.0.1:8765

scenario_open() {
  vm_ssh_in "mkdir -p $learn && cat >/tmp/ov/server.pl" <<'PERL'
use strict;
use IO::Socket::INET;
my $page = <<'HTML';
<!doctype html><meta charset="utf-8"><title>learn target</title>
<style>#t { display: block; width: 80vw; min-height: 90px; margin: 40px; padding: 10px; font-size: 20px; border: 1px solid }</style>
<body><script>
const kind = location.pathname.slice(1);
const t = document.createElement(kind == "rich" ? "div" : "input");
t.id = "t";
if (kind == "rich") t.contentEditable = "true"; else t.type = kind;
document.body.append(t);
t.focus();
const text = () => kind == "rich" ? t.textContent : t.value;
// From the top left of the main display. Safari has all its bars above the page.
const place = word => {
  const walker = document.createTreeWalker(t, NodeFilter.SHOW_TEXT);
  for (let node; node = walker.nextNode();) {
    const at = node.data.indexOf(word);
    if (at < 0) continue;
    const range = document.createRange();
    range.setStart(node, at);
    range.setEnd(node, at + word.length);
    const r = range.getBoundingClientRect();
    return [screenX + r.x, screenY + outerHeight - innerHeight + r.y, r.width, r.height];
  }
};
const say = isSent => {
  const places = {};
  for (const word of ["Vercel", "Stripe", "GitHub"]) places[word] = place(word);
  fetch("/say", {method: "POST", body: JSON.stringify({kind, text: text(), isSent, places})});
};
t.addEventListener("input", () => say(false));
t.addEventListener("keydown", event => {
  if (event.key != "Enter") return;
  event.preventDefault();
  if (kind == "rich") t.textContent = ""; else t.value = "";
  say(true);
});
say(false);
</script>
HTML
my $server = IO::Socket::INET->new(LocalAddr => "127.0.0.1", LocalPort => 8765, Listen => 20, ReuseAddr => 1) or die $!;
while (my $client = $server->accept) {
  my ($head, $length) = ("", 0);
  while (my $line = <$client>) {
    $head .= $line;
    $length = $1 if $line =~ /^Content-Length:\s*(\d+)/i;
    last if $line eq "\r\n";
  }
  if ($head =~ /^POST/) {
    read($client, my $body, $length);
    open(my $out, ">>", "/tmp/ov/learn/page.jsonl") or die $!;
    print $out "$body\n";
    close($out);
    print $client "HTTP/1.1 204 No Content\r\nConnection: close\r\n\r\n";
  } else {
    print $client "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: " . length($page) . "\r\nConnection: close\r\n\r\n$page";
  }
  close($client);
}
PERL
  vm_ssh "touch $learn/page.jsonl && (nohup perl /tmp/ov/server.pl >/tmp/ov/server.log 2>&1 &) && sleep 1 &&
    open -a Safari $learn_url/rich &&
    for i in \$(seq 1 60); do grep -q rich $learn/page.jsonl && break; sleep 0.5; done &&
    sleep 3 && pgrep -x Safari | head -1"
}

learn_do() { vm_ssh_in "cat >>$learn/commands" <<<"$1"; }

# Waits until events.jsonl has the text $1 after the last "step" line, up to $2 s (default 8).
learn_wait() {
  vm_ssh "for i in \$(seq 1 $((${2:-8} * 5))); do
    awk '/\"event\":\"step /{n=\"\"} {n=n \$0} END{print n}' $learn/events.jsonl | grep -q '$1' && exit 0
    sleep 0.2
  done; exit 1" || echo "no $1 in time" >&2
}

# A new step on a fresh page of the kind $2, with an EditLearner of its own.
learn_step() {
  learn_do "step $1"
  learn_wait "step $1"
  if [[ -n "${2:-}" ]]; then
    vm_ssh "before=\$(wc -l <$learn/page.jsonl); open -a Safari $learn_url/$2
      for i in \$(seq 1 40); do [ \$(wc -l <$learn/page.jsonl) -gt \$before ] && break; sleep 0.25; done; sleep 1"
  fi
  learn_do start
}

learn_paste() {
  learn_do "paste $1"
  sleep 2
}

# Moves the caret $2 times to the $1, selects the 6 letters before it and types $3, then the other steps.
# Arrows alone: the VNC server of the guest swaps Option and Command.
learn_fix() {
  local keys=() _
  for _ in $(seq 1 "$2"); do keys+=("{$1}"); done
  for _ in 1 2 3 4 5 6; do keys+=("{shift+left}"); done
  vm_keys "${keys[@]}" "${@:3}"
}

# What is there of EditLearner in the app, seen from outside.
learn_count() {
  vm_ssh "pid=\$(pgrep -x OpenVocally | head -1)
    sudo heap \$pid >/tmp/ov/heap.txt 2>&1
    sudo sample \$pid 1 -file /tmp/ov/sample.txt >/dev/null 2>&1
    echo '$1' observers \$(awk '/AXObserver/{n+=\$1} END{print n+0}' /tmp/ov/heap.txt) \
      threads \$(grep -c 'com.openvocally.edit-learning' /tmp/ov/sample.txt) \
      classes \$(grep -c . /tmp/ov/heap.txt)" >>"$evidence/counts.txt"
}

scenario_run() {
  local text="Wdrażam to na wersel jutro" sleeping="/tmp/ov/Sleeping.app/Contents"
  : >"$evidence/counts.txt"
  swiftc -swift-version 5 -suppress-warnings -o "$evidence/sleeping-app" scripts/vm/guest/sleeping-app.swift
  vm_ssh_in "mkdir -p '$sleeping/MacOS' '$sleeping/Frameworks/Sleeping Helper (Renderer).app' &&
    cat >'$sleeping/MacOS/Sleeping' && chmod +x '$sleeping/MacOS/Sleeping' && touch $learn/woken.txt &&
    plutil -create xml1 '$sleeping/Info.plist' &&
    plutil -insert CFBundleIdentifier -string com.openvocally.sleeping '$sleeping/Info.plist' &&
    plutil -insert CFBundleExecutable -string Sleeping '$sleeping/Info.plist'" <"$evidence/sleeping-app"
  rm "$evidence/sleeping-app"
  vm_ssh "open -n -g '/Applications/OpenVocally Dev.app' --args -editLearner $learn -dataFolder /tmp/ov/data \
    -ApplePersistenceIgnoreState YES"
  for _ in $(seq 1 60); do
    vm_ssh "grep -q ready $learn/events.jsonl 2>/dev/null" && break
    sleep 1
  done

  learn_step fix rich
  learn_paste "$text"
  learn_fix left 6 Vercel
  learn_wait '"show"'
  sleep 1
  vm_screenshot "$evidence/offer.png"
  learn_do add
  learn_wait '"check"'
  learn_do stop

  learn_step several rich
  learn_paste "Płacę przez strajp i githab oraz wersel jutro"
  learn_fix left 27 Stripe "{wait:2}"
  learn_fix right 9 GitHub "{wait:2}"
  learn_fix right 12 Vercel
  sleep 18
  learn_do stop

  learn_step sent rich
  learn_paste "$text"
  learn_fix left 6 Vercel "{return}"
  sleep 3
  learn_do stop

  for kind in text password; do
    learn_step "$([[ $kind == text ]] && echo control || echo password)" "$kind"
    learn_paste "$text"
    learn_fix left 6 Vercel
    sleep 3
    learn_do stop
  done

  learn_step left rich
  learn_paste "$text"
  vm_ssh "open -a TextEdit; sleep 2; open -a Safari; sleep 1"
  learn_fix left 6 Vercel
  sleep 3
  learn_count left
  learn_do stop

  learn_step stopped rich
  learn_paste "$text"
  learn_count watching
  learn_do stop
  learn_wait '"stopped"'
  learn_count stopped
  learn_fix left 6 Vercel
  sleep 3

  learn_step killed rich
  learn_paste "$text"
  vm_ssh "killall -9 Safari; sleep 3"
  learn_count killed
  learn_do stop

  learn_step hung rich
  learn_paste "$text"
  vm_ssh "killall -STOP Safari com.apple.WebKit.WebContent"
  learn_do stop
  learn_wait '"stopped"' 20
  vm_ssh "killall -CONT Safari com.apple.WebKit.WebContent"

  vm_ssh "open /tmp/ov/Sleeping.app --args $learn/woken.txt; sleep 2"
  learn_step woken
  learn_do dictate
  learn_paste "$text"
  learn_fix left 6 Vercel
  sleep 2
  vm_screenshot "$evidence/woken.png"
  learn_do stop
  learn_wait '"stopped"'
  vm_ssh "echo stopped >>$learn/woken.txt"
  learn_step quit
  learn_do dictate
  sleep 1
  learn_do quit
  sleep 3
  vm_ssh "pgrep -x OpenVocally >/dev/null || echo quit >>$learn/woken.txt"

  local file
  for file in events.jsonl page.jsonl woken.txt; do vm_ssh "cat $learn/$file" >"$evidence/$file"; done
  vm_ssh "/usr/bin/log show --last 10m --style compact --predicate 'subsystem == \"com.openvocally.app\"'" \
    >"$evidence/app.log" || true
}

scenario_verdict() { python3 -I scripts/vm/learn-verdict.py "$evidence"; }
