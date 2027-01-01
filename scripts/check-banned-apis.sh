#!/bin/sh
set -eu

if [ "${1:-}" = "--help" ]; then
  cat <<'EOF'
Usage: scripts/check-banned-apis.sh

Fails on banned APIs in app code: print, NSLog, dump, fatalError, unowned and secrets in
UserDefaults. Fails on a concurrency escape hatch (@preconcurrency, nonisolated(unsafe),
@unchecked Sendable) unless the line ends with "// allowed: <reason>". Fails on a shell
script that resets permissions or matches processes by name unless the line ends with
"# allowed: <reason>". Fails on MenuBarExtra(isInserted:) bound to a projected value.
Fails on a log interpolation of a transcript, text, clipboard, pasteboard or audio samples
marked privacy: .public. Fails when OpenVocallyKit/Sources/EditLearning, which reads the text of other apps, uses a file,
network, settings, clipboard, process or log API, or a failure message, unless the line ends with "// allowed: <reason>".
Fails on composedMessage, and on OSLogStore or import OSLog outside
OpenVocallyKit/Sources/Diagnostics/LogArchive.swift.
EOF
  exit 0
fi
pattern='(^|[^A-Za-z_.])(print|debugPrint|NSLog|dump)\(|fatalError\(|\bunowned\b|UserDefaults\.standard\.set\([^)]*(token|key|secret|password)'
if grep -rnE "$pattern" --include='*.swift' App/Sources OpenVocallyKit/Sources; then
  echo "Banned API in app code. Use Logger with privacy annotations, typed errors and the Keychain instead." >&2
  exit 1
fi

escape_hatch='@preconcurrency|nonisolated\(unsafe\)|@unchecked[[:space:]]+Sendable'
status=0
for hit in $(grep -rnE "$escape_hatch" --include='*.swift' App/Sources OpenVocallyKit/Sources OpenVocallyKit/Tests | cut -d: -f1,2); do
  line=$(sed -n "${hit#*:}p" "${hit%%:*}")
  if ! printf '%s\n' "$line" | grep -qE '// allowed: [^ ]'; then
    echo "$hit: $line" >&2
    status=1
  fi
done
if [ "$status" -ne 0 ]; then
  echo "Concurrency escape hatch without a reason. Fix the isolation instead, or end the line with // allowed: <why the isolation is safe>." >&2
  exit 1
fi

shared_state='(^|[^A-Za-z_-])(tccutil[[:space:]]+reset|pkill|pgrep[^|;&]*[[:space:]]-[A-Za-z]*f)'
status=0
for file in $(git ls-files --cached --others --exclude-standard -- '*.sh' | grep -vxE 'scripts/(check-banned-apis|lint-scripts)\.sh'); do
  for n in $(grep -nE "$shared_state" "$file" | cut -d: -f1); do
    line=$(sed -n "${n}p" "$file")
    if ! printf '%s\n' "$line" | grep -qE '# allowed: [^ ]'; then
      echo "$file:$n: $line" >&2
      status=1
    fi
  done
done
if [ "$status" -ne 0 ]; then
  echo "Script resets permissions or matches processes by name or pattern. These hit every app with the same bundle ID or name. Match the exact executable path instead, or end the line with # allowed: <why it is safe>." >&2
  exit 1
fi

if find App/Sources OpenVocallyKit/Sources -name '*.swift' -exec perl -0ne 'print "$ARGV\n" if /isInserted:\s*\$/' {} + | grep .; then
  echo "MenuBarExtra(isInserted:) bound to a projected value. SwiftUI writes the same value back on every update and rebuilds the main menu in a loop at 100% CPU. Pass a Binding that writes only when the value changes, as App/Sources/App/OpenVocallyApp.swift does." >&2
  exit 1
fi

public_content='\\\([^)]*\b(transcript|text|clipboard|pasteboard|samples|audio|capture|fileName|name|url|partial)\b[^)]*,[[:space:]]*privacy:[[:space:]]*\.public'
if ! printf '%s\n' 'logger.notice("Pasted \(result.text, privacy: .public)")' | grep -qE "$public_content"; then
  echo "check-banned-apis: the user-content privacy rule no longer catches its planted line." >&2
  exit 1
fi
if ! printf '%s\n' 'logger.error("Deleting \(capture.fileName, privacy: .public) failed")' | grep -qE "$public_content"; then
  echo "check-banned-apis: the user-content privacy rule no longer catches its planted capture line." >&2
  exit 1
fi
if ! printf '%s\n' 'logger.error("Sealing \(partial.lastPathComponent, privacy: .public) as \(name, privacy: .public) at \(url, privacy: .public)")' | grep -qE "$public_content"; then
  echo "check-banned-apis: the user-content privacy rule no longer catches its planted file-name line." >&2
  exit 1
fi
if grep -rnE "$public_content" --include='*.swift' App/Sources OpenVocallyKit/Sources; then
  echo "User content logged as public. Drop privacy: .public (dynamic values are private by default), and log a count or length instead of the text." >&2
  exit 1
fi
field_text='FileManager|FileHandle|OutputStream|InputStream|write\(to|contentsOf:|contentsOfFile:|NSKeyedArchiver|URLSession|URLRequest|NWConnection|CFSocket|CF(Read|Write)?Stream|CFNotificationCenter|UserDefaults|CFPreferences|NSUbiquitousKeyValueStore|AppStorage|Pasteboard|Process\(|NSAppleScript|[])A-Za-z0-9_?!]\.open(Application|URL)?\(|NSXPCConnection|DistributedNotificationCenter|[Ll]ogger|OSLog|os_log|syslog|Signpost|AXUIElementPostKeyboardEvent|CGEvent|import[[:space:]]+(os|WebKit|OSLog|Network|SQLite3|GRDB|Storage|Diagnostics)\b|(assertion|precondition)Failure\([^)]|fatalError\([^)]|(assert|precondition)\(.*,|(^|[^A-Za-z_.])(f?print|f?puts|fopen|fwrite|socket)[a-z]*\('
for planted in 'logger.debug("\(field)")' 'let logger = Logger(subsystem: "a", category: "b")' 'import os' \
  'try text.write(to: url, atomically: true, encoding: .utf8)' 'URLSession.shared.dataTask(with: request)' \
  'UserDefaults.standard.set(text, forKey: "last")' 'FileManager.default.createFile(atPath: path, contents: data)' \
  'assertionFailure("\(text)")' 'preconditionFailure(text)' 'fatalError(text)' 'precondition(isOpen, "\(text)")' \
  'assert(isOpen, text)' 'NSWorkspace.shared.open(url)' \
  'workspace.open(url)' 'workspace?.openApplication(at: url, configuration: configuration)' \
  'CFNotificationCenterPostNotification(center, name, nil, nil, true)' \
  'CFWriteStreamCreateWithFile(nil, url)' 'CFReadStreamOpen(stream)' 'String(contentsOfFile: path, encoding: .utf8)' \
  'NSXPCConnection(serviceName: name)' 'DistributedNotificationCenter.default().post(name: name, object: text)' \
  'NSUbiquitousKeyValueStore.default.set(text, forKey: "last")' 'NSKeyedArchiver(requiringSecureCoding: true)' \
  'import WebKit'; do
  if ! printf '%s\n' "$planted" | grep -qE "$field_text"; then
    echo "check-banned-apis: the rule for EditLearning no longer catches: $planted" >&2
    exit 1
  fi
done
if grep -rnE "$field_text" --include='*.swift' OpenVocallyKit/Sources/EditLearning | grep -vE '// allowed: [^ ]'; then
  echo "EditLearning reads the text of other apps, so it has no file, network, settings, clipboard, process or log API and no failure message. Return a value to the caller instead, or end the line with // allowed: <why no text of a field gets there>." >&2
  exit 1
fi
if grep -rn 'composedMessage' --include='*.swift' App/Sources OpenVocallyKit/Sources OpenVocallyKit/Tests; then
  echo "composedMessage reveals default-private log values in process. Rebuild the line with LogRedactor.redact." >&2
  exit 1
fi

if grep -rnE 'OSLogStore|^[[:space:]]*import[[:space:]]+OSLog\b' --include='*.swift' App/Sources OpenVocallyKit/Sources OpenVocallyKit/Tests \
  | grep -v '^OpenVocallyKit/Sources/Diagnostics/LogArchive\.swift:'; then
  echo "Read logs only through Diagnostics/LogArchive.swift, which redacts each entry as it reads it." >&2
  exit 1
fi
