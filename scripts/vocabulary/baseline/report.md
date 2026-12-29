# Baseline of every model

`texts.jsonl` holds the texts that every model wrote for the shared corpus. This report shows their
scores. The columns are explained in [`../README.md`](../README.md#read-the-report).

- **Setup:** measured on 2026-12-29 on an M1 Pro with macOS 27.2.1, FluidAudio 0.18.8 and
  whisper.cpp v1.9.5. All audio is synthetic. Each clip ran once per model.
- **`parakeetV3`, `parakeetUltra`, `whisperTurbo`, `cohereNano`, `cohereFull`:** `model-bench` with
  the `shipping` strategy, which is the app's own runtime, and `--pace settled --no-warmup`.
- **`appleDictation`, `appleSpeech`:** the Debug app, through `apple-texts.sh`. Apple Speech has no
  Polish, so it has no `pl` or `mixed` texts.
- **Reruns:** seven clips were reworded after the first pass and ran again on every model.
- **Latency:** not measured.

This command rewrites everything from the Models heading down:

```sh
scripts/vocabulary/report.py scripts/vocabulary/baseline/texts.jsonl --update scripts/vocabulary/baseline/report.md
```

## Models

| Model | Language | Clips | WER | Terms right | Terms right % | Only spelling wrong | Missed | Distractors right | False terms |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| parakeetV3 | en | 80 | 6.9% | 24/51 | 47.1% | 17 | 10 | 30/31 | 0 |
| parakeetV3 | mixed | 48 | 12.7% | 28/90 | 31.1% | 14 | 48 | 13/14 | 0 |
| parakeetV3 | pl | 72 | 16.7% | 15/42 | 35.7% | 7 | 20 | 25/30 | 0 |
| parakeetUltra | en | 80 | 6.3% | 25/51 | 49.0% | 16 | 10 | 30/31 | 0 |
| parakeetUltra | mixed | 48 | 12.0% | 30/90 | 33.3% | 17 | 43 | 14/14 | 0 |
| parakeetUltra | pl | 72 | 15.6% | 14/42 | 33.3% | 8 | 20 | 26/30 | 0 |
| whisperTurbo | en | 80 | 6.0% | 26/51 | 51.0% | 16 | 9 | 30/31 | 0 |
| whisperTurbo | mixed | 48 | 9.7% | 48/90 | 53.3% | 14 | 28 | 14/14 | 0 |
| whisperTurbo | pl | 72 | 16.4% | 18/42 | 42.9% | 7 | 17 | 27/30 | 0 |
| cohereNano | en | 80 | 6.0% | 27/51 | 52.9% | 16 | 8 | 30/31 | 0 |
| cohereNano | mixed | 48 | 8.6% | 50/90 | 55.6% | 14 | 26 | 14/14 | 0 |
| cohereNano | pl | 72 | 13.0% | 18/42 | 42.9% | 7 | 17 | 26/30 | 0 |
| cohereFull | en | 80 | 4.0% | 33/51 | 64.7% | 12 | 6 | 31/31 | 0 |
| cohereFull | mixed | 48 | 6.1% | 56/90 | 62.2% | 15 | 19 | 14/14 | 0 |
| cohereFull | pl | 72 | 7.0% | 26/42 | 61.9% | 3 | 13 | 28/30 | 0 |
| appleDictation | en | 80 | 15.5% | 11/51 | 21.6% | 17 | 23 | 24/31 | 0 |
| appleDictation | mixed | 48 | 25.1% | 4/90 | 4.4% | 1 | 85 | 13/14 | 0 |
| appleDictation | pl | 72 | 19.3% | 11/42 | 26.2% | 2 | 29 | 19/30 | 1 |
| appleSpeech | en | 80 | 12.5% | 18/51 | 35.3% | 15 | 18 | 25/31 | 0 |

## Terms

| Language | Term | parakeetV3 | parakeetUltra | whisperTurbo | cohereNano | cohereFull | appleDictation | appleSpeech |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| en | Aiden | ok | ok | ok | ok | ok | ok | Aiden → aid and |
| en | API | ok | ok | ok | ok | ok | ok | ok |
| en | CI | ok | ok | ok | ok | ok | ok | ok |
| en | Claude | ok | ok | ok | ok | ok | ok | ok |
| en | Codex | Codex → codex | ok | Codex → 2 codecs | ok | ok | Codex → Who | Codex → codex |
| en | Cursor | Cursor → cursor | Cursor → cursor | Cursor → cursor | Cursor → cursor | Cursor → cursor | Cursor → filing cursor | Cursor → cursor |
| en | Dax | Dax → Ducks | Dax → Ducks | Dax → Dux | Dax → Ducks | Dax → Ducks | Dax → Ducks; Dax → Jack's | Dax → Ducks |
| en | Figma | ok | ok | ok | ok | ok | Figma → Sigma | Figma → figma |
| en | GitHub | ok | ok | ok | ok | ok | GitHub → Geetha | GitHub → Geethub |
| en | GPUI | ok | ok | ok | ok | ok | ok | ok |
| en | Hex | Hex → hex | Hex → hex | Hex → hex | Hex → hex | Hex → hex | Hex → hacks; Hex → he | ok |
| en | HiveMind | HiveMind → Hive Mind | HiveMind → Hive Mind | HiveMind → hive mind | HiveMind → Hive Mind | ok | HiveMind → hive mind | HiveMind → hive mind |
| en | JSON | ok | ok | ok | ok | ok | JSON → Jason | JSON → Jason |
| en | Kit | ok | Kit → Git | Kit → Kid | ok | ok | Kit → kid | Kit → kid |
| en | Kubernetes | ok | ok | ok | ok | ok | Kubernetes → Cuban needs; Kubernetes → Cuban eats | Kubernetes → Kubernitz; Kubernetes → Cuba needs |
| en | Linear | ok | Linear → Dunan linear | ok | Linear → linear | Linear → linear | Linear → linear | ok |
| en | LLM | ok | ok | ok | ok | ok | ok | ok |
| en | nginx | nginx → Engine X | nginx → Engine X | nginx → NGINX | nginx → Nginx | nginx → Nginx | nginx → engine X | nginx → engine X |
| en | Nguyen | Nguyen → Newen | Nguyen → Newen | ok | Nguyen → Newen | ok | Nguyen → Ewen | Nguyen → Newen |
| en | Notion | Notion → notion | Notion → notion | ok | ok | ok | Notion → notion | Notion → notion |
| en | OAuth | ok | ok | ok | ok | ok | OAuth → Olaf | OAuth → O off |
| en | OpenCode | OpenCode → Open code; OpenCode → open code | OpenCode → Open code; OpenCode → open code | OpenCode → Open code; OpenCode → open code | OpenCode → Open code; OpenCode → open code | OpenCode → Open code; OpenCode → Open Code | OpenCode → (nothing); OpenCode → open code | OpenCode → Open code; OpenCode → open code |
| en | OpenVocally | OpenVocally → open vocally; OpenVocally → Open vocally | OpenVocally → open vocally; OpenVocally → Open vocally | OpenVocally → open vocally; OpenVocally → Open vocally | OpenVocally → open vocally; OpenVocally → Open Vocally | OpenVocally → open vocally; OpenVocally → Open vocally | OpenVocally → open vocally; OpenVocally → Open vocally | OpenVocally → open vocally; OpenVocally → Open vocally |
| en | Parakeet | Parakeet → parakeet | Parakeet → parakeet | Parakeet → parakeet | Parakeet → parakeet | ok | Parakeet → Lord parakeet | Parakeet → parakeet |
| en | pnpm | pnpm → PNPM | pnpm → PNPM | pnpm → PNPM | pnpm → PNPM | ok | pnpm → PNPM | pnpm → PNPM |
| en | Postgres | Postgres → postgars | ok | Postgres → postgas | Postgres → postgas | ok | Postgres → and posters | Postgres → posters |
| en | Raycast | ok | ok | Raycast → raycast | ok | ok | Raycast → Ray cast | ok |
| en | Rune | Rune → rune | ok | ok | ok | ok | Rune → room | Rune → Roon |
| en | Scrawl | Scrawl → scroll | Scrawl → scroll | Scrawl → scroll | Scrawl → scroll | Scrawl → scroll | Scrawl → You scroll | Scrawl → You scroll |
| en | Siobhan | Siobhan → Chavon | Siobhan → Chavon | ok | ok | ok | ok | ok |
| en | Slack | ok | ok | ok | ok | ok | ok | ok |
| en | Sparkle | ok | ok | ok | ok | ok | Sparkle → sparkle | ok |
| en | SQL | ok | ok | ok | ok | ok | ok | ok |
| en | Supabase | Supabase → Superbase; Supabase → Superbase | Supabase → Superbase; Supabase → Superbase | Supabase → Superbase; Supabase → Superbase | Supabase → Superbase; Supabase → Superbase | Supabase → Superbase; Supabase → Superbase | Supabase → super bass; Supabase → Super bass | Supabase → Superbase; Supabase → Superbase |
| en | SwiftUI | SwiftUI → Swift UI | SwiftUI → Swift UI | ok | SwiftUI → Swift UI | SwiftUI → Swift UI | SwiftUI → swift UI | ok |
| en | Tailscale | Tailscale → tail scale | Tailscale → tailscale | Tailscale → tail scale | Tailscale → tail scale | Tailscale → tail scale | Tailscale → tail scale | Tailscale → tail scale |
| en | TypeScript | TypeScript → and type script | TypeScript → and type script | TypeScript → and type script | TypeScript → and type script | ok | TypeScript → pastor and type script | TypeScript → pastor and type script |
| en | useEffect | useEffect → use effect | useEffect → use effect | useEffect → use effect | useEffect → use effect | useEffect → use effect | useEffect → use effect | useEffect → use effect |
| en | Vercel | Vercel → versal; Vercel → versal | Vercel → versal; Vercel → versal | Vercel → Versal; Vercel → versal | Vercel → Versal; Vercel → versal | Vercel → Versal; Vercel → versal | Vercel → Verel; Vercel → verse | Vercel → Versal; Vercel → versal |
| en | WebSocket | WebSocket → web socket | WebSocket → web socket | WebSocket → web socket | WebSocket → web socket | WebSocket → web socket | WebSocket → web socket | WebSocket → web socket |
| en | Xcode | ok | ok | ok | ok | ok | Xcode → X code | ok |
| en | YAML | ok | ok | YAML → yaml | ok | ok | YAML → ML | YAML → Tamil |
| mixed | API | ok | ok | ok | ok | ok | API → (nothing); API → (nothing) | - |
| mixed | branch | ok | ok | branchu → branczu | branchu → branczu | branchu → branczu | branchu → bratu | - |
| mixed | CI | CI → sija i; CI → SII; CI → się jaj, witest | CI → siaj; CI → konfigurację się; CI → się i, witest | CI → si aj; CI → konfigurację i się | CI → SIA; CI → siaj | CI → siaj; CI → siła; CI → się i | CI → nasi; CI → się; CI → Przyspieszy | - |
| mixed | commit | commit → komit; commity → komity | commit → komit; commity → komity | commity → komity | commity → komity | commity → komity | commit → komi; commity → komitety | - |
| mixed | deploy | deployu → giployunex.js | deployu → giploju | ok | ok | ok | deploy → (nothing); deployu → next ja | - |
| mixed | Docker | Dockera → docera | Dockera → do Scara | Dockerze → dotckerze | Dockera → do CKRA; Dockerze → Docskerze | Dockera → dockera | Dockera → do; Dockerze → Ustaw lokal Gresa | - |
| mixed | Drizzle | Drizzle → Drizzl | Drizzle → drizzle; Drizzle → Drizzl | ok | ok | ok | Drizzle → które; Drizzle → (nothing) | - |
| mixed | endpoint | endpointem → zęt po intem | endpointem → Nt po intem | ok | endpointem → zent po lintem | ok | endpointem → współdziałając; endpoint → Napiszę po; endpoint → swoim; endpoint → (nothing) | - |
| mixed | ESLint | ESLint → S Lint; ESLint → S-Lint | ESLint → Slint; ESLint → S-Lint | ESLint → S-Lint | ESLint → S-Lint; ESLint → Eslind | ESLint → Slint; ESLint → Slint | ESLint → Przyspieszy; ESLint → (nothing) | - |
| mixed | feature flag | feature flagą → feature flagu; feature flagą → feature flagu | feature flagą → feature flagu. Wyłącz; feature flagą → feature flagu | feature flagą → feature flagu; feature flagą → feature flagu | feature flagą → feature flagu; feature flagą → feature flagu | feature flagą → feature flagu; feature flagą → feature flagu | feature flagą → Flago wyłącz; feature flagą → Flago | - |
| mixed | GitHub | GitHubie → gitabie | GitHubie → gitabie | ok | GitHubie → Gitabie | ok | GitHubie → gitarze | - |
| mixed | JSON | ok | ok | ok | ok | ok | JSON → Jason | - |
| mixed | middleware | middleware → middleer | middleware → Middler | ok | ok | ok | middleware → Miller; middleware → Miler; middleware → (nothing) | - |
| mixed | Next.js | Next.js → giployunex.js; Next.js → NextJ zgubi | Next.js → NextJS | ok | ok | ok | Next.js → next ja; Next.js → next zgubi | - |
| mixed | Playwright | Playwrightem → playwrightem; Playwright → playwright | Playwrightem → playwrightem; Playwright → playwright | ok | Playwrightem → playwrightem | ok | Playwrightem → play; Playwright → Klej | - |
| mixed | pnpm | pnpm → Pnp | pnpm → PNP | pnpm → PNPM | pnpm → PNPM | pnpm → PNPM | pnpm → (nothing) | - |
| mixed | Postgres | Postgresie → postgresie; Postgres → postgres; Postgresa → postgresa; Postgresa → postgresa | Postgresie → postgresie; Postgres → postgres; Postgresa → postgresa; Postgresa → postgresa | Postgresie → postgresie; Postgres → postgres | Postgresie → postgresie; Postgres → postgres | ok | Postgresie → kongresie; Postgres → post gres; Postgresa → Ustaw lokal Gresa | - |
| mixed | Prisma | Prismy → Prism; Prismie → prizmie | Prismy → Prism; Prismie → prismie | Prismy → Prism; Prismie → priźmie | Prismie → priśmie | Prismy → Prisma; Prismie → pryzmie | Prismy → (nothing); Prismie → pryzmie | - |
| mixed | props | propsy → proxy | propsy → proxy; propsów → proksów; propsy → proxy | propsy → proxy | ok | ok | propsy → pro; propsów → włosów | - |
| mixed | pull request | ok | ok | ok | ok | ok | pull request → (nothing) | - |
| mixed | React | Reacta → RIATA; Reacta → RIAKTA; Reactem → reactem | Reacta → Reactas listu; Reacta → React | ok | Reacta → reakta | ok | Reacta → lista; Reacta → jak; Reactem → (nothing) | - |
| mixed | Redis | Redisie → redesie; Redisie → rebisie; Redisa → reguisa; Redisa → Rebisa | Redisie → revisie; Redisie → revisie; Redisa → regisa; Redisa → Regisa | Redisie → redisie; Redisa → Reddisa; Redisa → Reddisa | ok | ok | Redisie → się; Redisie → lesie; Redisa → Raisa; Redisa → Ustaw lokal Gresa | - |
| mixed | refactor | ok | ok | ok | ok | ok | refactor → reflektor; refactor → reflektor | - |
| mixed | rollback | ok | ok | ok | ok | ok | rollback → (nothing); rollback → (nothing) | - |
| mixed | Slack | Slacku → slacku | Slacku → slacku | Slacku → slaku | ok | ok | Slacku → (nothing) | - |
| mixed | SQL | ok | ok | ok | ok | ok | SQL → (nothing) | - |
| mixed | staging | staging → stajink | ok | ok | ok | ok | stagingu → standingu; stagingu → standingu; staging → (nothing); stagingu → standingu | - |
| mixed | Storybook | Storybooku → storybooku; Storybook → Storybug; Storybooku → storybooku | Storybooku → storybooku; Storybooku → storybooku | Storybooku → storybooku; Storybooku → storybooku | Storybook → storybook; Storybooku → storybooku | Storybooku → storybooku | Storybooku → story; Storybook → to; Storybooku → stoku | - |
| mixed | Tailwind | Tailwinda → Stalwinda | Tailwinda → Stylewinda | Tailwindzie → tej luindzie; Tailwinda → Tailwind'a | Tailwinda → Stylewinda | Tailwinda → Stylewinda | Tailwindzie → stadzie; Tailwinda → tej dobie Osobne | - |
| mixed | TanStack Query | TanStack Query → ThansTackQuery useń zbędne use it; TanStack Query → tan stack qr | TanStack Query → Thanstack QR i Use; TanStack Query → ten stack QR | TanStack Query → tanztak query; TanStack Query → tan stack query | TanStack Query → Tanstack Query Use Unzbędny Use State; TanStack Query → Tanstack query | TanStack Query → Tanstack Query; TanStack Query → ten stack query | TanStack Query → (nothing); TanStack Query → ten tekst | - |
| mixed | Turborepo | Turborepo → turbori po; Turborepo → TurboRepo | Turborepo → Turbo i po minie; Turborepo → TurboRepo | Turborepo → TurboRip opominie; Turborepo → Turbo Repo | Turborepo → Turboli popominie; Turborepo → TurboRipo | Turborepo → Turbo Repo; Turborepo → TurboRipo | Turborepo → turbo; Turborepo → turbo | - |
| mixed | TypeScript | TypeScript → Type skrypt | TypeScript → Type skrypt | ok | ok | ok | TypeScript → skrypt | - |
| mixed | useEffect | useEffect → Who cu use effect; useEffect → use-effekt; useEffect → Jus-infekt | useEffect → Fuku use Effect; useEffect → Jus effekt; useEffect → Justinfekt | useEffect → huku use effect; useEffect → już infekt; useEffect → już infekt | useEffect → HUK Use Infect; useEffect → use effect; useEffect → już Infect | useEffect → use effect; useEffect → use effect; useEffect → use effect | useEffect → Efekt; useEffect → jest; useEffect → jest efekt | - |
| mixed | useMemo | useMemo → USMEMO; useMemo → Jusmemo | useMemo → USMemo; useMemo → Just memo | useMemo → Just Memo; useMemo → już memo | useMemo → ósmemo; useMemo → już memo | useMemo → UseMemo; useMemo → use memo | useMemo → ósmej; useMemo → moneta | - |
| mixed | useState | useState → views z tejet; useState → ThansTackQuery useń zbędne use it; useState → use state | useState → trzyma views stayet; useState → niezbędne use stayet; useState → use state | useState → views state; useState → use state; useState → już state | useState → views state; useState → Use Unzbędny Use State; useState → use state | useState → ViewState; useState → use state; useState → use state | useState → wstęp; useState → zbędne; useState → jest | - |
| mixed | Vercel | Vercelu → werselu | Vercelu → werselu | Vercelu → werselu | Vercelu → werselu | Vercelu → werselu | Vercelu → weselu | - |
| mixed | Vite | Vite → wid; Vite → WIT | Vite → Nawid; Vite → WIT | Vite → vid; Vite → Vita | Vite → wid; Vite → VIT | Vite → VIT; Vite → WIT | Vite → (nothing); Vite → (nothing) | - |
| mixed | Vitest | Vitest → Vitesdu; Vitest → się jaj, witest | Vitest → Vites; Vitest → się i, witest | Vitest → Witezd; Vitest → VTEST | ok | Vitest → się i Vitest | Vitest → (nothing); Vitest → Przyspieszy | - |
| mixed | webhook | webhooka → webhoca | webhooka → Webhooka | ok | webhook → łeb hook | ok | webhook → (nothing); Webhook → My; webhooka → (nothing) | - |
| mixed | Zod | Zodzie → zodzie; Zoda → Z; Zod → zot | Zodzie → zodzie; Zod → zot | Zodzie → zodzie; Zoda → ZODA; Zod → z od | Zodzie → zodzie; Zoda → ZODA; Zod → z od | Zodzie → ZODzie; Zoda → ZODA; Zod → z od | Zodzie → wodzie; Zoda → (nothing); Zod → (nothing) | - |
| pl | Allegro | ok | ok | ok | ok | ok | ok | - |
| pl | API | API → Това е па изврат за пусто листа | API → Това по извраца пустолиста | API → Toła P. i zwraca apostolisty | API → EPI | API → EPI | API → (nothing) | - |
| pl | BLIK | BLIKIEM → blikiem | BLIKIEM → blikiem | BLIKIEM → blikiem | BLIKIEM → blikiem | BLIKIEM → blikiem | ok | - |
| pl | branch | ok | ok | branch → brancz | ok | ok | ok | - |
| pl | Brzozowska | ok | ok | ok | ok | ok | ok | - |
| pl | Claude | Claude'a → Kloda; Claude → Klot | Claude'a → Kloda; Claude → Klot | Claude'a → Kloda | Claude'a → Kloda; Claude → Klot | Claude'a → Kloda; Claude → Klot | Claude'a → loda; Claude → Klucz | - |
| pl | Codex | Codexem → kodeksem | Codexem → kodeksem | Codexem → kodeksem | Codexem → kodeksem | Codexem → kodeksem | Codexem → kodeksem | - |
| pl | commit | commit → komit, boksuje | commit → Co w niej ostatni komit, boksuje | commit → komit | ok | commit → komit | commit → komi | - |
| pl | Cursor | Cursorze → kursorze | Cursorze → kursorze | Cursorze → kursorze | Cursorze → kursorze | Cursorze → kursorze | Cursorze → kolorze | - |
| pl | deploy | ok | deploy → diploy | deploy → diplo i | ok | ok | deploy → (nothing) | - |
| pl | Dudziak | ok | ok | ok | ok | ok | Dudziaka → Dudzika | - |
| pl | Figma | Figmie → figmie; Figmę → figmę | Figmie → figmie; Figmę → figmę | Figmie → FIGmie; Figmę → Figma | Figmę → figmę | Figmę → Figma | Figmie → firmie; Figmę → firmę | - |
| pl | GitHub | GitHubie → gitabie; GitHuba → gitaba | GitHubie → gitabie; GitHuba → gitaba | GitHubie → gitabie; GitHuba → Gitaba | GitHubie → Gitabie; GitHuba → GitHub | GitHubie → Gitabie | GitHubie → gitarze; GitHuba → GTA | - |
| pl | InPost | InPostu → impostu | InPostu → impostu | InPostu → in postu | InPostu → in postu | InPostu → impostu | ok | - |
| pl | Jira | Jirze → girze | Jirze → girze | Jirze → gilze | Jirze → dżiże | Jirze → dzisze | Jirze → biurze | - |
| pl | JSON | ok | ok | ok | ok | ok | JSON → Jason | - |
| pl | KSeF | KSeF → ksew | KSeF → Ksew | KSeF → KSEF | KSeF → KSEF | KSeF → KSEF | KSeF → (nothing) | - |
| pl | Kubernetes | ok | ok | ok | ok | ok | Kubernetesa → Kusa | - |
| pl | MVP | ok | ok | ok | ok | ok | MVP → WiP | - |
| pl | NIP | ok | ok | ok | ok | ok | NIP → (nothing) | - |
| pl | Notion | Notion → nocean | Notion → notion | Notion → Sovnowszyn | ok | ok | ok | - |
| pl | OpenVocally | OpenVocally → wołpen wokali | OpenVocally → open wokali | OpenVocally → Open Vocally | OpenVocally → open wokali | OpenVocally → Open Wokali | OpenVocally → wokali | - |
| pl | PESEL | ok | ok | ok | ok | ok | PESEL → Pesel | - |
| pl | Postgres | Postgresa → postgresa | Postgresa → postgresa | Postgresa → postgresa | Postgresa → postgresa | ok | ok | - |
| pl | pull request | pull requesta → pól i kwesta | pull requesta → pól Requesta | ok | pull requesta → puliknesta | ok | pull requesta → (nothing) | - |
| pl | RODO | RODO → Rodo | RODO → Rodo | ok | RODO → rodo | ok | RODO → jedną | - |
| pl | Slack | ok | Slacku → slacku | Slacku → slaku | Slacku → slaku | ok | Slacku → (nothing) | - |
| pl | SQL | SQL → sql | ok | ok | ok | ok | SQL → SKL | - |
| pl | Supabase | Supabase → supa BS; Supabase'a → super bejsa | Supabase → Supa BS; Supabase'a → Superbasea | Supabase → Superberries; Supabase'a → Superbase'a | Supabase → Superbase; Supabase'a → Superbase'a | ok | Supabase → Trzymajmy super; Supabase'a → super | - |
| pl | Szczygieł | ok | ok | ok | ok | ok | ok | - |
| pl | TypeScript | TypeScript → taek skrypt | TypeScript → type skrypt | ok | ok | ok | TypeScript → skrypt | - |
| pl | Vercel | Vercela → wersela; Vercelu → werselu | Vercela → wersela; Vercelu → werselu | Vercela → Wersela; Vercelu → werselu | Vercela → Wersela; Vercelu → werselu | Vercela → Wersela; Vercelu → werselu | Vercela → Wesela; Vercelu → weselu | - |
| pl | Wojciech | ok | ok | ok | ok | ok | ok | - |
| pl | Xcode | Xcode → Wix Code | Xcode → Urucham test Wix Code | ok | Xcode → test Weak Scope | ok | Xcode → (nothing) | - |
| pl | ZUS | ok | ok | ok | ZUS → skład Klezus | ok | ZUS → zus | - |
| pl | Żabka | Żabce → żabce | Żabce → żabce | Żabce → żabce | Żabce → żabce | Żabce → żabce | ok | - |

## False terms

| Model | Clip | Term | Text |
| --- | --- | --- | --- |
| appleDictation | pl-plain-szczygiel-1 | Szczygieł | Na gazie usiadł kolorowy Szczygieł |
