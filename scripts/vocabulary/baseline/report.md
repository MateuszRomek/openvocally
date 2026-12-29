# Baseline of every model

`texts.jsonl` holds the texts that every model wrote for the shared corpus. This report shows their
scores. The columns are explained in [`../README.md`](../README.md#read-the-report).

- **Setup:** measured on 2026-12-29 on an M1 Pro with macOS 27.2.1, FluidAudio 0.18.8 and
  whisper.cpp v1.9.5. All audio is synthetic. Each clip ran once per model.
- **`parakeetV3`, `parakeetUltra`, `whisperTurbo`, `cohereNano`, `cohereFull`:** `model-bench` with
  the `shipping` strategy, which is the app's own runtime, and `--pace settled --no-warmup`.
- **`appleDictation`, `appleSpeech`:** the Debug app, through `apple-texts.sh`. Apple Speech has no
  Polish, so it has no `pl` or `mixed` texts.
- **Reruns:** after the first pass of the `model-bench` models, `spoken` was reworded in 12 clips where
  the voice swallowed or blurred ordinary words. Those clips ran again on all five models, and only the
  new texts are kept. Two more rewordings did not help and were undone. The Apple models ran after that.
  Later, seven clips got new sentences and ran again on every model of their language:
  `en-term-oauth-1` and `mixed-term-form-3`, `-endpoint-1`, `-endpoint-2`, `-docker-1`, `-flag-1` and
  `-test-3`. Two of them, `-endpoint-2` and `-docker-1`, were reworded once more after the
  `model-bench` models misheard ordinary words, and ran on those models a second time. Only the texts of
  the final sentences are kept.
- **Latency:** not measured.

This command rewrites everything from the Models heading down:

```sh
scripts/vocabulary/report.py scripts/vocabulary/baseline/texts.jsonl --update scripts/vocabulary/baseline/report.md
```

## Models

| Model | Language | Clips | WER | Terms right | Terms right % | Only spelling wrong | Missed | Distractors right | False terms |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| parakeetV3 | en | 83 | 2.7% | 32/51 | 62.7% | 12 | 7 | 40/40 | 0 |
| parakeetV3 | mixed | 48 | 12.7% | 24/90 | 26.7% | 14 | 52 | 13/14 | 0 |
| parakeetV3 | pl | 73 | 7.1% | 13/43 | 30.2% | 9 | 21 | 25/30 | 0 |
| parakeetUltra | en | 83 | 2.5% | 31/51 | 60.8% | 11 | 9 | 40/40 | 0 |
| parakeetUltra | mixed | 48 | 11.8% | 28/90 | 31.1% | 16 | 46 | 14/14 | 0 |
| parakeetUltra | pl | 73 | 7.2% | 12/43 | 27.9% | 10 | 21 | 23/30 | 0 |
| whisperTurbo | en | 83 | 2.0% | 30/51 | 58.8% | 16 | 5 | 39/40 | 0 |
| whisperTurbo | mixed | 48 | 9.3% | 41/90 | 45.6% | 16 | 33 | 14/14 | 0 |
| whisperTurbo | pl | 73 | 6.1% | 19/43 | 44.2% | 9 | 15 | 28/30 | 0 |
| cohereNano | en | 83 | 2.3% | 33/51 | 64.7% | 11 | 7 | 40/40 | 0 |
| cohereNano | mixed | 48 | 8.2% | 47/90 | 52.2% | 10 | 33 | 14/14 | 0 |
| cohereNano | pl | 73 | 5.0% | 19/43 | 44.2% | 8 | 16 | 27/30 | 0 |
| cohereFull | en | 83 | 1.9% | 36/51 | 70.6% | 11 | 4 | 40/40 | 0 |
| cohereFull | mixed | 48 | 5.5% | 55/90 | 61.1% | 18 | 17 | 14/14 | 0 |
| cohereFull | pl | 73 | 2.5% | 26/43 | 60.5% | 4 | 13 | 29/30 | 0 |
| appleDictation | en | 83 | 7.7% | 14/51 | 27.5% | 10 | 27 | 37/40 | 0 |
| appleDictation | mixed | 48 | 23.2% | 2/90 | 2.2% | 0 | 88 | 13/14 | 0 |
| appleDictation | pl | 73 | 12.4% | 12/43 | 27.9% | 3 | 28 | 27/30 | 2 |
| appleSpeech | en | 83 | 6.4% | 19/51 | 37.3% | 15 | 17 | 38/40 | 0 |

## Terms

| Language | Term | parakeetV3 | parakeetUltra | whisperTurbo | cohereNano | cohereFull | appleDictation | appleSpeech |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| en | API | ok | ok | ok | ok | ok | ok | ok |
| en | branch | ok | ok | ok | ok | ok | ok | ok |
| en | CI | ok | ok | ok | ok | ok | CI → See I was read | ok |
| en | Claude | ok | ok | ok | ok | ok | ok | ok |
| en | Codex | Codex → codex | ok | Codex → codex | ok | ok | Codex → Hilda | Codex → codex |
| en | Cursor | Cursor → cursor | Cursor → cursor | Cursor → cursor | Cursor → cursor | Cursor → cursor | Cursor → curse | Cursor → cursor |
| en | Docker | ok | ok | ok | ok | ok | Docker → docker | ok |
| en | Drizzle | ok | ok | Drizzle → drizzle | ok | ok | Drizzle → drizzle | Drizzle → drizzle |
| en | endpoint | ok | ok | ok | ok | ok | endpoint → Dollar end point | ok |
| en | feature flag | ok | ok | ok | ok | ok | ok | ok |
| en | Figma | ok | ok | Figma → figmar | ok | ok | Figma → figment | Figma → figma |
| en | GitHub | ok | ok | GitHub → github | ok | ok | GitHub → Geetha | GitHub → Geethub |
| en | JSON | ok | ok | JSON → json | ok | ok | JSON → Jason | JSON → Jason |
| en | Kubernetes | ok | ok | ok | ok | ok | Kubernetes → Cuban needs; Kubernetes → Cuban eats clustered | Kubernetes → Kuber needs; Kubernetes → Cuban eats clustered |
| en | Linear | Linear → linear | Linear → linear | Linear → linear | Linear → linear | Linear → linear | Linear → linear | Linear → and linear |
| en | LLM | ok | ok | ok | ok | ok | ok | ok |
| en | nginx | nginx → engine X | nginx → engine X | nginx → NGINX | nginx → engine X | nginx → Nginx | nginx → engine X | nginx → engine X |
| en | Nguyen | Nguyen → Newen | Nguyen → Newen | ok | Nguyen → Newen | ok | Nguyen → Ewen | Nguyen → Newin |
| en | Notion | ok | ok | ok | ok | ok | Notion → notion | Notion → notion |
| en | OAuth | ok | ok | ok | ok | ok | OAuth → O off, correct | OAuth → OR 3 direct |
| en | OpenVocally | OpenVocally → open vocally; OpenVocally → Open vocally | OpenVocally → open vocally; OpenVocally → Open vocally | OpenVocally → open vocally; OpenVocally → Open vocally | OpenVocally → open vocally; OpenVocally → Open vocally | OpenVocally → open vocally; OpenVocally → Open vocally | OpenVocally → vocally; OpenVocally → Open vocally | OpenVocally → open vocally; OpenVocally → Open vocally |
| en | Playwright | Playwright → playwright | Playwright → playwright | Playwright → playwright | Playwright → playwright | Playwright → playwright | Playwright → playwright test | Playwright → playwright |
| en | pnpm | pnpm → PNPM | pnpm → PNPM | ok | pnpm → PNPM | ok | pnpm → PPM | pnpm → PNPM |
| en | Postgres | ok | Postgres → Postgaz | Postgres → Postguz | Postgres → PostGIS | ok | Postgres → cashier post bill | Postgres → cashier. Postbus |
| en | pull request | ok | ok | ok | ok | ok | pull request → pool request | pull request → bull request |
| en | Raycast | Raycast → ray cast | Raycast → recast | Raycast → raycast | Raycast → raycast | Raycast → raycast | Raycast → rate cost | ok |
| en | React | ok | ok | React → react | ok | ok | React → reacted | React → react |
| en | Redis | ok | ok | ok | ok | ok | Redis → (nothing) | ok |
| en | refactor | ok | ok | ok | ok | ok | ok | ok |
| en | rollback | ok | ok | ok | ok | ok | ok | ok |
| en | Siobhan | Siobhan → Chavan | Siobhan → Chavon | ok | ok | ok | ok | ok |
| en | Slack | ok | ok | ok | ok | ok | ok | ok |
| en | SQL | ok | ok | ok | ok | ok | ok | ok |
| en | staging | ok | ok | ok | ok | ok | ok | ok |
| en | Supabase | Supabase → superbass; Supabase → Superbase | Supabase → Superbase; Supabase → Superbase | Supabase → Superbase; Supabase → Superbay | Supabase → super base; Supabase → Superbase | Supabase → Superbase; Supabase → Superbase | Supabase → super bass; Supabase → Superbase stop | Supabase → super baseful; Supabase → Superbased |
| en | SwiftUI | SwiftUI → Swift UI | SwiftUI → Swift UI | ok | SwiftUI → Swift UI | SwiftUI → Swift UI | ok | ok |
| en | Tailscale | Tailscale → tail scale | Tailscale → tail scale | Tailscale → tail scale | Tailscale → tailscale | Tailscale → tail scale | Tailscale → tail scale | Tailscale → tail scaled |
| en | Tailwind | ok | Tailwind → tailwind | Tailwind → tailwind | ok | ok | Tailwind → tell wind | Tailwind → until wind |
| en | TypeScript | ok | ok | ok | ok | ok | TypeScript → type squid tears | TypeScript → type script |
| en | useEffect | useEffect → use effect | useEffect → use effect | useEffect → use effect | useEffect → use effect | useEffect → use effect | useEffect → to use effect | useEffect → use effect |
| en | Vercel | Vercel → Versal; Vercel → versal | Vercel → Versal; Vercel → versal | Vercel → versal | Vercel → Versal; Vercel → Versal | Vercel → Versal; Vercel → versal | Vercel → Vermeil; Vercel → (nothing) | Vercel → Versal; Vercel → vessel |
| en | webhook | ok | ok | ok | ok | ok | webhook → web look | webhook → web book |
| en | WebSocket | WebSocket → web socket | WebSocket → web socket | WebSocket → web socket | WebSocket → web socket | WebSocket → web socket | WebSocket → socket | WebSocket → web socket |
| en | Xcode | ok | ok | ok | ok | ok | Xcode → X code | Xcode → X code |
| en | YAML | ok | ok | ok | ok | ok | YAML → camel | YAML → camel |
| mixed | API | ok | ok | ok | ok | ok | API → (nothing); API → (nothing) | - |
| mixed | branch | ok | ok | branchu → branczu | branchu → branczu | branchu → branczu | branchu → ranczu | - |
| mixed | CI | CI → siej; CI → si jaj; CI → siaj | CI → SII | ok | CI → nasi jaj; CI → siaj | CI → nasi AI; CI → siaj; CI → siaj | CI → (nothing); CI → (nothing); CI → (nothing) | - |
| mixed | commit | commit → komit; commity → komity | commit → komit; commity → komity | commit → Mikomit; commity → komity | commity → komity | commity → komity | commit → komi; commity → komitety | - |
| mixed | deploy | deploy → Giploy; deployu → diploju | deploy → Giploy; deployu → diploju | ok | ok | ok | deploy → Pójść; deployu → Polo | - |
| mixed | Docker | Dockera → dockara; Dockerze → dockerze | Dockera → Doccara; Dockerze → Dotskerze | Dockerze → dotckerze | Dockera → dockera; Dockerze → dockerze | Dockera → dockera; Dockerze → dockerze | Dockera → teraz; Dockerze → (nothing) | - |
| mixed | Drizzle | Drizzle → drizzel; Drizzle → Drezy | Drizzle → drizzle; Drizzle → Drizel | ok | ok | ok | Drizzle → gry które; Drizzle → drodze | - |
| mixed | endpoint | endpointem → NTPOIN-tem | endpointem → Ntpointem | endpoint → Endpoint | endpoint → Endpoint | ok | endpointem → policjantem; endpoint → ten point; endpoint → (nothing); endpoint → (nothing) | - |
| mixed | ESLint | ESLint → S-lint; ESLint → S-Lint | ESLint → S-Lint; ESLint → S-Lint | ESLint → S-Lint; ESLint → S-Lint | ESLint → S-Lint; ESLint → S-Lint | ESLint → S-Lint; ESLint → Slint | ESLint → nie czekali; ESLint → (nothing) | - |
| mixed | feature flag | ok | ok | ok | ok | ok | feature flagą → z flagą; feature flagą → flaga | - |
| mixed | GitHub | GitHubie → gitie | GitHubie → gitabie | ok | GitHubie → Gitabie | ok | GitHubie → gitarze | - |
| mixed | JSON | ok | ok | ok | ok | ok | JSON → Jason | - |
| mixed | middleware | middleware → Middleware | middleware → middlear; middleware → Middleware | middleware → Middleware | middleware → Midlr; middleware → Midlure | ok | middleware → Miler; middleware → (nothing); middleware → (nothing) | - |
| mixed | Next.js | Next.js → NexGJS; Next.js → NextJ zgubi | Next.js → aneks GJ jest milcze | ok | Next.js → aneks.js | ok | Next.js → aneks jest; Next.js → next | - |
| mixed | Playwright | Playwrightem → playwright'em; Playwright → playright | Playwrightem → playwrightem | Playwright → playwright | Playwrightem → playwrightem | Playwright → playwright | Playwrightem → przeklikać latem; Playwright → Klej | - |
| mixed | pnpm | pnpm → PNP | pnpm → PNPM | pnpm → PNPM | pnpm → PNPM | pnpm → PNPM | pnpm → M | - |
| mixed | Postgres | Postgresie → postgresie; Postgres → postgres; Postgresa → postgresa; Postgresa → postgresa | Postgresie → postgresie; Postgres → postgres; Postgresa → postgresa; Postgresa → postgresa | Postgresie → postgresie; Postgres → post grę spadnie; Postgresa → postgresa | Postgres → postgrę spadnie; Postgresa → postgresa | Postgresie → postgresie; Postgres → postgres; Postgresa → postgresa | Postgresie → post dresie; Postgres → porę spadnie; Postgresa → post | - |
| mixed | Prisma | Prismy → PRISM; Prismie → prizmie | Prismy → Prism; Prismie → prismie | Prismy → prismy; Prismie → priźmie | Prismie → piśmie | Prismie → pryzmie | Prismy → (nothing); Prismie → piśmie | - |
| mixed | props | propsy → proxy; propsy → proxy; propsów → proksów; propsy → proxy | propsy → proxy; propsy → proxy; propsów → proksów; propsy → proxy | propsy → proxy; propsy → proksy; propsów → proksów; propsy → proxy | ok | ok | propsy → krosy; propsy → (nothing); propsów → jest krok | - |
| mixed | pull request | ok | ok | ok | ok | ok | pull request → (nothing) | - |
| mixed | React | Reacta → osobne komponenty jak ta; Reacta → RIAK-ta; Reactem → jaktem | Reacta → jak ta; Reacta → Ryak Tatakmuli | Reacta → reacta | Reacta → reakta | ok | Reacta → (nothing); Reacta → jak; Reactem → tym | - |
| mixed | Redis | Redisie → reguisie; Redisa → Readisa | Redisie → rebisie; Redisie → regiie; Redisa → Regisa; Redisa → Regisa | Redisie → rebisie; Redisie → regisie; Redisa → Rebisa; Redisa → reddisa | Redisie → rekisie; Redisa → Radisa | ok | Redisie → remisie; Redisie → red; Redisa → Raisa czy; Redisa → (nothing) | - |
| mixed | refactor | refactor → refaktoryjnową | refactor → refaktoryjnową | ok | refactor → refaktory | ok | refactor → reflektor; refactor → reflektor | - |
| mixed | rollback | ok | ok | ok | ok | ok | rollback → Robek; rollback → (nothing) | - |
| mixed | Slack | ok | ok | ok | ok | ok | Slacku → stage | - |
| mixed | SQL | ok | ok | ok | ok | ok | SQL → robię; SQL → (nothing) | - |
| mixed | staging | staging → stajging | ok | ok | ok | ok | stagingu → standingu; stagingu → (nothing); staging → Pójść; stagingu → stage wyłącz | - |
| mixed | Storybook | Storybook → storyb; Storybooku → storybooku | Storybooku → storybooku; Storybook → storybook; Storybooku → storybooku | Storybooku → storybooku; Storybook → storybook | Storybooku → storybooku | Storybooku → storybooku; Storybook → storybook | Storybooku → stoliku; Storybook → (nothing); Storybooku → 100 | - |
| mixed | Tailwind | Tailwindzie → Tailuindzie; Tailwinda → klasy Luinda | Tailwindzie → Tejlindzie; Tailwinda → klasy Luinda | Tailwindzie → tej luindzie; Tailwinda → klastej Luinda | Tailwinda → klasy Luinde | Tailwinda → Tailwind | Tailwindzie → tej rundzie; Tailwinda → (nothing) | - |
| mixed | TanStack Query | TanStack Query → tan stack culery; TanStack Query → Tanstack QR | TanStack Query → tan stack cholery; TanStack Query → Tanstack Qulery | TanStack Query → ten stack coolery; TanStack Query → tan stack query | TanStack Query → tan stack QR; TanStack Query → Tanstack QR | TanStack Query → ten stack QR; TanStack Query → Tanstack QR | TanStack Query → (nothing); TanStack Query → (nothing) | - |
| mixed | Turborepo | Turborepo → Turboripo; Turborepo → TurboRepo | Turborepo → nie wpominie Turbo Repo; Turborepo → TurboRico | Turborepo → Turbo Repo; Turborepo → Turbo Repo | Turborepo → TurboRipo; Turborepo → TurboRipo | Turborepo → TurboRipo; Turborepo → TurboRipo | Turborepo → turbo; Turborepo → turbo | - |
| mixed | TypeScript | TypeScript → Tajskrypt | TypeScript → Type skrypt | ok | ok | ok | TypeScript → Daj skrypt | - |
| mixed | useEffect | useEffect → use effect; useEffect → use-effect; useEffect → use effect | useEffect → use infekt; useEffect → use effekt; useEffect → use effect | useEffect → już efekt; useEffect → już efekt; useEffect → już efekt | useEffect → use effect; useEffect → już efekt; useEffect → już efekt | useEffect → use effect; useEffect → use effect; useEffect → use effect | useEffect → efekt; useEffect → To jest efekt; useEffect → jest efekt | - |
| mixed | useMemo | useMemo → 8; useMemo → Jus memo | useMemo → USME; useMemo → tuce memo | useMemo → just memo; useMemo → już memo | useMemo → ósmemo; useMemo → już memo | useMemo → use memo; useMemo → use memo | useMemo → (nothing); useMemo → (nothing) | - |
| mixed | useState | useState → zostawił z tejt; useState → już stayek; useState → use stajec | useState → zostawił z tejet; useState → use stait; useState → use stajec | useState → state; useState → już state; useState → już state | useState → zostawił z state; useState → use state; useState → już stajetnie | useState → use state; useState → use state; useState → use state | useState → (nothing); useState → jest; useState → jest | - |
| mixed | Vercel | Vercelu → werselu | Vercelu → Werselu | Vercelu → Werselu | Vercelu → werselu | Vercelu → werselu | Vercelu → weselu | - |
| mixed | Vite | Vite → wid; Vite → WIT | Vite → wid; Vite → WIT | Vite → vid; Vite → VIT | Vite → wid; Vite → VIT | Vite → wid; Vite → wid | Vite → (nothing); Vite → Wit | - |
| mixed | Vitest | Vitest → V test; Vitest → witest | Vitest → V-test; Vitest → witest | Vitest → V-test; Vitest → V-test | Vitest → V-test | ok | Vitest → test; Vitest → (nothing) | - |
| mixed | webhook | webhook → łeb huki; Webhook → Łep huk; webhooka → łebhuka | webhook → Ulephook; webhooka → Webhooka | webhooka → Webhooka | webhook → łeb huk | ok | webhook → póki; Webhook → (nothing); webhooka → to | - |
| mixed | Zod | Zodzie → zodzie; Zoda → zoda; Zod → zot | Zodzie → zodzie; Zod → Zot | Zodzie → zodzie; Zoda → ZODA; Zod → ZOT | Zodzie → zodzie; Zod → Zot | Zodzie → ZODzie; Zod → Zot | Zodzie → wodzie; Zoda → (nothing); Zod → azot | - |
| pl | Allegro | ok | ok | ok | ok | ok | ok | - |
| pl | API | ok | ok | ok | API → EPI | ok | API → (nothing) | - |
| pl | BLIK | BLIKIEM → blikiem | BLIKIEM → blikiem | BLIKIEM → blikiem | BLIKIEM → blikiem | BLIKIEM → blikiem | ok | - |
| pl | branch | branch → brand | branch → brand | branch → brancz | ok | ok | ok | - |
| pl | Brzozowska | ok | Brzozowskiej → rannie brzozowskiej | ok | ok | ok | ok | - |
| pl | Claude | Claude'a → Cloda; Claude → Klot | Claude'a → Clauda; Claude → Klot | Claude'a → Cloda | Claude'a → Kloda | Claude'a → Kloda | Claude'a → loda; Claude → Klucz | - |
| pl | Codex | Codexem → kodeksem | Codexem → kodeksem | Codexem → kodeksem | Codexem → kodeksem | Codexem → kodeksem | Codexem → kodeksem | - |
| pl | commit | commit → komit | commit → komit | commit → komit | ok | commit → komit | commit → komi | - |
| pl | Cursor | Cursorze → kursorze | Cursorze → kursorze | Cursorze → kursorze | Cursorze → kursorze | Cursorze → kursorze | Cursorze → kursie | - |
| pl | deploy | deploy → diplo i | deploy → diplo i | ok | ok | ok | deploy → i | - |
| pl | Dudziak | ok | ok | Dudziaka → dudziaka | Dudziaka → dudziaka | ok | Dudziaka → (nothing) | - |
| pl | Figma | Figmie → figmie; Figmę → figmę | Figmie → figmie; Figmę → figmę | Figmie → FIGmie; Figmę → figmę | Figmie → firmie; Figmę → figmę | Figmę → figmę | Figmie → (nothing); Figmę → (nothing) | - |
| pl | GitHub | GitHubie → gitabie; GitHuba → gitaba | GitHubie → gitabie; GitHuba → gitaba | GitHubie → gitabie; GitHuba → GitHub'a | GitHubie → Gitabie; GitHuba → Gitaba | GitHubie → Gitabie; GitHuba → Gitaba | GitHubie → gitarze; GitHuba → gitara | - |
| pl | InPost | InPostu → impostu | InPostu → impostu | InPostu → in postu | InPostu → in postu | InPostu → impostu | ok | - |
| pl | Jira | Jirze → girze | Jirze → birze | Jirze → dzirze | Jirze → dziże | Jirze → dziurze | Jirze → (nothing) | - |
| pl | JSON | JSON → Jason | ok | ok | JSON → Jason | JSON → Jason | JSON → Jason | - |
| pl | KSeF | KSeF → ksef | KSeF → ksef | KSeF → Ksef | KSeF → Ksef | KSeF → KSEF | KSeF → chce | - |
| pl | Kubernetes | Kubernetesa → kubernetesa | ok | ok | ok | ok | Kubernetesa → Kutesa | - |
| pl | MVP | ok | ok | ok | ok | ok | MVP → (nothing) | - |
| pl | NIP | ok | ok | ok | NIP → nip | ok | NIP → (nothing) | - |
| pl | Notion | ok | ok | ok | ok | ok | ok | - |
| pl | OpenVocally | OpenVocally → wołpen wokali | OpenVocally → open wokali | OpenVocally → open vocal | OpenVocally → Open wokalii | OpenVocally → open wokali | OpenVocally → dyktuje wokali | - |
| pl | PESEL | ok | ok | ok | ok | ok | PESEL → pesel | - |
| pl | Postgres | Postgresa → postgresa | Postgresa → postgresa | Postgresa → postgresa | ok | ok | ok | - |
| pl | pull request | pull requesta → pul i kulesta | pull requesta → pól i kulesta | pull requesta → pul rikulesta | pull requesta → pulrikłesta | ok | pull requesta → (nothing) | - |
| pl | RODO | ok | RODO → rogo | ok | RODO → rodo | ok | RODO → Rodo | - |
| pl | Slack | Slacku → slacku | Slacku → slacku | Slacku → slaku | Slacku → slaku | ok | Slacku → szlaku | - |
| pl | SQL | ok | ok | ok | ok | ok | SQL → (nothing) | - |
| pl | Supabase | Supabase → supa BS; Supabase'a → supa bejsa | Supabase → Supa BS; Supabase'a → superbase | Supabase → Superberries; Supabase'a → sub-abase | Supabase → Superbase | Supabase'a → Supabeisa | Supabase → super; Supabase'a → Besa | - |
| pl | Szczygieł | Szczygieł → Szczygił | Szczygieł → Szczygel | ok | ok | ok | ok | - |
| pl | TypeScript | TypeScript → type skrypt | TypeScript → type skrypt | ok | ok | ok | TypeScript → skrypt | - |
| pl | Vercel | Vercela → wersela; Vercelu → werselu | Vercela → wersela; Vercelu → werselu | Vercela → Wersela; Vercelu → wersę lubiiała | Vercela → Wersela; Vercelu → werselu | Vercela → wersela; Vercelu → werselu | Vercela → Wesela; Vercelu → lubię | - |
| pl | Wojciech | ok | ok | ok | ok | ok | ok | - |
| pl | Xcode | Xcode → X kołt | Xcode → X kołt | ok | Xcode → X-Coat | ok | Xcode → (nothing) | - |
| pl | ZUS | ZUS-u → ZUSU | ZUS → Zus; ZUS-u → ZUSu | ZUS → Nazus | ok | ok | ZUS → zus | - |
| pl | Żabka | Żabce → żabce | Żabce → żabce | Żabce → żabce | Żabce → żabce | Żabce → żabce | ok | - |

## False terms

| Model | Clip | Term | Text |
| --- | --- | --- | --- |
| appleDictation | pl-plain-zabka-1 | Żabka | Przyda się Żabka i taśma trzeba dokręcić Kran w kuchni |
| appleDictation | pl-plain-szczygiel-1 | Szczygieł | Od świtu drze się Szczygieł pod oknem więc gdzieś pracuje w słuchawkach |
