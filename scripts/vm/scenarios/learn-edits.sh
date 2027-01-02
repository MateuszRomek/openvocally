#!/usr/bin/env bash
# Sourced by scripts/vm/check.sh: fixes words of dictations in Safari and checks what the app makes of it.

if [[ "${1:-}" == "--help" ]]; then
  cat <<'HELP'
Usage: source scripts/vm/scenarios/learn-edits.sh (from scripts/vm/check.sh)

Runs the Debug app as a person does, with -learnHarness in place of the voice and the shortcut. The
settings are those of a new install. The keys and the clicks are real, from the VM's VNC server. In the
steps with "says", a given text stands in for what the model heard. Each step has a page or an app of its
own, and the learning is off in between. Only the first step does not turn it on, so it fails when a new
install has it off:

  fix      says a text. A word fixed in a contenteditable is offered at its place, next to the page's own
           getBoundingClientRect
  again    a dictation hides the offer, and it comes back after it
  several  three words fixed one after the other are each offered at their pause, and the first two return
  sent     a fix followed at once by Return, which empties the field, is offered in the pill
  control  the same fix in <input type=text> is offered
  password the same keys in <input type=password> give nothing
  front    TextEdit in front takes the offer away
  left     a switch to TextEdit and back ends the watch: no offer, no AXObserver
  killed   Safari is killed while it is watched: no AXObserver is left
  hung     Safari is suspended while it is watched: turning it off still returns
  woken    an app that names no focused field (scripts/vm/guest/sleeping-app.swift) is woken by a
           dictation, read, and put back when the learning goes off
  own      OpenVocally's own window in front takes the offer away
  off      turned off, it takes the offer away. No AXObserver and no thread is left, nothing is saved, and
           the next fix gives nothing
  whole    a WAV file goes through the model and the word is fixed. A click on the word in the offer opens
           OpenVocally's own field. "Vercel" is typed there, Add is clicked, and the same WAV file comes out
           right
  quit     Add is clicked while Safari is suspended, and OpenVocally quits at once: the word is on disk, and
           an app that was woken is put back

Observers and threads are counted from outside the app, with heap and sample. Evidence:
events.jsonl (the harness), page.jsonl (the page), counts.txt, woken.txt, vocabulary.txt, quit.txt, app.log,
offer.png, settings.png, typed.png and woken.png.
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
<!doctype html><meta charset="utf-8"><meta name="color-scheme" content="dark"><title>learn target</title>
<style>#t { display: block; width: 80vw; min-height: 90px; margin: 40px; padding: 10px; font-size: 20px; border: 1px solid }</style>
<body><script>
const kind = location.pathname.slice(1), step = location.search.slice(1);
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
  fetch("/say", {method: "POST", body: JSON.stringify({kind, step, text: text(), isSent, places})});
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
  done; exit 1" || {
    echo "no $1 in time" >&2
    vm_screenshot "$evidence/late.png"
  }
}

# A new step on a fresh page of the kind $2, with a learner of its own.
learn_step() {
  learn_do "step $1"
  learn_wait "step $1"
  [[ -z "${2:-}" ]] || learn_page "$2?$1"
  # The first step has the learner that a new install has.
  [[ "$1" == fix ]] || learn_do on
}

learn_page() {
  vm_ssh "before=\$(wc -l <$learn/page.jsonl); open -a Safari '$learn_url/$1'
    for i in \$(seq 1 40); do [ \$(wc -l <$learn/page.jsonl) -gt \$before ] && break; sleep 0.25; done; sleep 1"
}

# Dictates with the command $1 and waits for the end.
learn_dictate() {
  local before
  before="$(vm_ssh "grep -c dictated $learn/events.jsonl" || true)"
  learn_do "$1"
  vm_ssh "for i in \$(seq 1 300); do [ \$(grep -c dictated $learn/events.jsonl) -gt ${before:-0} ] && exit 0
    sleep 0.1; done; exit 1" || echo "no end of: $1" >&2
}

learn_collect() {
  local file
  for file in events.jsonl page.jsonl woken.txt; do vm_ssh "cat $learn/$file" >"$evidence/$file"; done
  vm_ssh "/usr/bin/log show --last 30m --info --debug --style compact \
    --predicate 'subsystem == \"com.openvocally.app\"'" >"$evidence/app.log" || true
}

# The last value of the key $1 in events.jsonl, as "x,y" for vnc.py. Of a rectangle it is the middle.
learn_point() {
  vm_ssh "cat $learn/events.jsonl" | python3 -I -c '
import json, sys
found = [e[sys.argv[1]] for e in map(json.loads, sys.stdin) if e.get(sys.argv[1]) and e["event"] == sys.argv[2]][-1]
x, y, w, h = (found + [0, 0])[:4]
# The framebuffer has two pixels for a point.
print("%d,%d" % (2 * x + w, 2 * y + h))' "$1" "$2" || {
    learn_collect
    vm_die "events.jsonl has no $2."
  }
}

# Moves the caret $2 times to the $1, selects as many letters before it as $3 has and types $3, then the
# other steps. Each word is heard with as many letters as it has.
# Arrows alone: the VNC server of the guest swaps Option and Command.
learn_fix() {
  local keys=() _
  for _ in $(seq 1 "$2"); do keys+=("{$1}"); done
  for _ in $(seq 1 ${#3}); do keys+=("{shift+left}"); done
  vm_keys "${keys[@]}" "${@:3}"
}

# What is there of the learning in the app, seen from outside.
learn_count() {
  vm_ssh "pid=\$(pgrep -x OpenVocally | head -1)
    sudo heap \$pid >/tmp/ov/heap.txt 2>&1
    sudo sample \$pid 1 -file /tmp/ov/sample.txt >/dev/null 2>&1
    echo '$1' observers \$(awk '/AXObserver/{n+=\$1} END{print n+0}' /tmp/ov/heap.txt) \
      threads \$(grep -c 'com.openvocally.edit-learning' /tmp/ov/sample.txt) \
      classes \$(grep -c . /tmp/ov/heap.txt)" >>"$evidence/counts.txt"
}

scenario_run() {
  local text="Wdrażam to na wersel jutro" sleeping="/tmp/ov/Sleeping.app/Contents" kind control
  : >"$evidence/counts.txt"
  swiftc -swift-version 5 -suppress-warnings -o "$evidence/sleeping-app" scripts/vm/guest/sleeping-app.swift
  vm_ssh_in "mkdir -p '$sleeping/MacOS' '$sleeping/Frameworks/Sleeping Helper (Renderer).app' &&
    cat >'$sleeping/MacOS/Sleeping' && chmod +x '$sleeping/MacOS/Sleeping' && touch $learn/woken.txt &&
    plutil -create xml1 '$sleeping/Info.plist' &&
    plutil -insert CFBundleIdentifier -string com.openvocally.sleeping '$sleeping/Info.plist' &&
    plutil -insert CFBundleExecutable -string Sleeping '$sleeping/Info.plist'" <"$evidence/sleeping-app"
  rm "$evidence/sleeping-app"
  # The model hears "na wersela" in it.
  afconvert -f WAVE -d LEI16@16000 -c 1 scripts/vocabulary/corpus/audio/pl-term-vercel-1.flac "$evidence/voice.wav"
  vm_ssh_in "cat >/tmp/ov/voice.wav" <"$evidence/voice.wav"
  vm_ssh "open -n -g '/Applications/OpenVocally Dev.app' --args -learnHarness $learn -dataFolder /tmp/ov/data \
    -modelFolder '/Volumes/My Shared Files/models' -transcription.modelID $model -onboarding.completed YES -appTheme dark \
    -ApplePersistenceIgnoreState YES"
  for _ in $(seq 1 180); do
    vm_ssh "grep -q ready $learn/events.jsonl 2>/dev/null" && break
    sleep 1
  done

  learn_step fix rich
  learn_dictate "say $text"
  learn_fix left 6 Vercel
  learn_wait '"shown"'
  vm_screenshot "$evidence/offer.png"
  learn_do off

  learn_step again rich
  learn_dictate "say $text"
  learn_fix left 6 Vercel
  learn_wait '"shown"'
  # As its own word at the end of the text, or the app takes it for no dictation of its own.
  vm_keys "{right}" "{right}" "{right}" "{right}" "{right}" "{right}"
  learn_dictate "say , tak"
  sleep 4
  learn_do off

  learn_step several rich
  learn_dictate "say Płacę przez strajp i githab oraz wersel jutro"
  learn_fix left 27 Stripe "{wait:2}"
  learn_fix right 9 GitHub "{wait:2}"
  learn_fix right 12 Vercel
  sleep 18
  learn_do off

  learn_step sent rich
  learn_dictate "say $text"
  learn_fix left 6 Vercel "{return}"
  sleep 3
  learn_do off

  for kind in text password; do
    learn_step "$([[ $kind == text ]] && echo control || echo password)" "$kind"
    learn_dictate "say $text"
    learn_fix left 6 Vercel
    sleep 3
    learn_do off
  done

  learn_step front rich
  learn_dictate "say $text"
  learn_fix left 6 Vercel
  learn_wait '"shown"'
  vm_ssh "open -a TextEdit; sleep 1"
  learn_do "TextEdit is in front"
  learn_do off

  learn_step left rich
  learn_dictate "say $text"
  vm_ssh "open -a TextEdit; sleep 2; open -a Safari; sleep 1"
  learn_fix left 6 Vercel
  sleep 3
  learn_count left
  learn_do off

  learn_step killed rich
  learn_dictate "say $text"
  learn_count watching
  vm_ssh "killall -9 Safari; sleep 3"
  learn_count killed
  learn_do off

  learn_step hung rich
  learn_dictate "say $text"
  vm_ssh "killall -STOP Safari com.apple.WebKit.WebContent"
  learn_do off
  learn_wait '"stopped"' 20
  vm_ssh "killall -CONT Safari com.apple.WebKit.WebContent"

  vm_ssh "open /tmp/ov/Sleeping.app --args $learn/woken.txt; sleep 2"
  learn_step woken
  learn_dictate "say $text"
  learn_fix left 6 Vercel
  sleep 2
  vm_screenshot "$evidence/woken.png"
  learn_do off
  learn_wait '"stopped"'
  vm_ssh "echo stopped >>$learn/woken.txt"

  learn_step own rich
  learn_dictate "say $text"
  learn_fix left 6 Vercel
  learn_wait '"shown"'
  # The offer stays while the pointer is on it, so its time does not end here.
  vm_keys "{move:$(learn_point add shown)}" "{wait:5}"
  learn_do "the pointer is on it"
  learn_do settings
  learn_wait '"hide"'
  learn_do "our window is in front"
  learn_wait "our window"
  vm_screenshot "$evidence/settings.png"
  learn_do off

  learn_step off rich
  learn_dictate "say $text"
  learn_fix left 6 Vercel
  learn_wait '"shown"'
  learn_do off
  learn_wait '"stopped"'
  learn_count off
  vm_ssh "cat /tmp/ov/data/vocabulary.json 2>/dev/null" >"$evidence/vocabulary.txt" || true
  learn_page "rich?after"
  learn_dictate "say $text"
  learn_fix left 6 Vercel
  sleep 3

  learn_do "step whole"
  learn_wait "step whole"
  learn_do on
  learn_page "rich?whole"
  learn_dictate "dictate /tmp/ov/voice.wav"
  learn_fix left "$(vm_ssh "tail -1 $learn/page.jsonl" | python3 -I -c '
import json, sys
print(len(json.load(sys.stdin)["text"].partition("wersela")[2]))')" Vercela
  learn_wait '"shown"'
  vm_keys "{click:$(learn_point edit shown)}" "{wait:1}" Vercel
  # An offer that is not being typed or pointed at would be gone by then.
  vm_keys "{move:20,800}" "{wait:6}"
  vm_screenshot "$evidence/typed.png"
  # The offer got wider for the field.
  learn_do typed
  learn_wait '"typed"'
  vm_keys "{click:$(learn_point add typed)}"
  learn_wait '"check"'
  learn_page "rich?right"
  learn_dictate "dictate /tmp/ov/voice.wav"
  sleep 1

  vm_ssh "open /tmp/ov/Sleeping.app; sleep 1"
  learn_dictate "say Tak"
  learn_do "step quit"
  learn_wait "step quit"
  learn_page "rich?quit"
  learn_dictate "say Wrzucam to na githab jutro"
  learn_fix left 6 GitHub
  learn_wait '"shown"'
  control="$(learn_point add shown)"
  vm_ssh "killall -STOP Safari com.apple.WebKit.WebContent"
  vm_keys "{click:$control}"
  learn_do quit
  sleep 4
  vm_ssh "cat /tmp/ov/data/vocabulary.json" >"$evidence/quit.txt" || true
  vm_ssh "pgrep -x OpenVocally >/dev/null || echo quit >>$learn/woken.txt"

  learn_collect
}

scenario_verdict() { python3 -I scripts/vm/learn-verdict.py "$evidence"; }
