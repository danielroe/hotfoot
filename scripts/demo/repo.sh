#!/usr/bin/env bash
# Makes the repository that the recording shows, with a signing key and a remote of its own.
# usage: repo.sh HOME_DIR
set -euo pipefail

export HOME="$1"
export GIT_CONFIG_NOSYSTEM=1
origin="$HOME/.origin/kettle.git"
repo="$HOME/kettle"
rm -rf "$origin" "$repo"
mkdir -p "$HOME/.ssh" "$repo/src" "$repo/test"

key="$HOME/.ssh/demo"
[ -f "$key" ] || ssh-keygen -q -t ed25519 -N '' -C robin@example.com -f "$key"
echo "robin@example.com $(cat "$key.pub")" > "$HOME/.ssh/allowed_signers"

cat > "$HOME/.gitconfig" <<EOF
[user]
	name = Robin Hale
	email = robin@example.com
	signingKey = $key.pub
[gpg]
	format = ssh
[gpg "ssh"]
	allowedSignersFile = $HOME/.ssh/allowed_signers
[commit]
	gpgSign = true
[init]
	defaultBranch = main
EOF

git init -q --bare "$origin"
cd "$repo"
git init -q
git remote add origin "$origin"

now="$(date +%s)"
signed=true
# usage: commit MINUTES_AGO MESSAGE
commit() {
  local when="$((now - $1 * 60)) +0000"
  git add -A
  GIT_AUTHOR_DATE="$when" GIT_COMMITTER_DATE="$when" git -c commit.gpgSign="$signed" commit -q -m "$2"
}
# usage: change FILE PERL_SUBSTITUTION
change() { perl -0pi -e "$2" "$1"; }

cat > README.md <<'EOF'
# kettle

Boils water.
EOF
commit 9000 'chore: init'

cat > src/heater.ts <<'EOF'
export class Heater {
  temperature = 20
  #power = 0

  on(power = 5) {
    this.#power = power
  }

  off() {
    this.#power = 0
  }

  async tick() {
    this.temperature += this.#power
  }
}
EOF
cat > src/kettle.ts <<'EOF'
import { Heater } from './heater.ts'
import { Lid } from './lid.ts'
import type { KettleOptions } from './options.ts'

export class Kettle {
  readonly lid = new Lid()
  #heater = new Heater()
  #target: number

  constructor(options: KettleOptions = {}) {
    this.#target = options.target ?? 100
  }

  get temperature() {
    return this.#heater.temperature
  }

  async boil() {
    this.#heater.on()
    while (this.temperature < this.#target) {
      await this.#heater.tick()
    }
    this.#heater.off()
  }
}
EOF
cat > src/lid.ts <<'EOF'
export class Lid {
  open = false

  toggle() {
    this.open = !this.open
  }
}
EOF
cat > src/options.ts <<'EOF'
export interface KettleOptions {
  /** Temperature to stop at, in °C. */
  target?: number
}
EOF
commit 7300 'feat: boil water'

cat > src/format.ts <<'EOF'
export function celsius(value: number) {
  return value + '°C'
}

export function fahrenheit(value: number) {
  return value * 1.8 + 32 + '°F'
}
EOF
cat > src/timer.ts <<'EOF'
export function wait(ms: number) {
  return new Promise(resolve => setTimeout(resolve, ms))
}
EOF
commit 6100 'feat: show the temperature'

cat > test/kettle.test.ts <<'EOF'
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { Kettle } from '../src/kettle.ts'

test('boils', async () => {
  const kettle = new Kettle()
  await kettle.boil()
  assert.equal(kettle.temperature, 100)
})
EOF
cat > test/format.test.ts <<'EOF'
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { celsius } from '../src/format.ts'

test('formats a temperature', () => {
  assert.equal(celsius(20), '20°C')
})
EOF
commit 5800 'test: check that it boils'
git push -q origin main
git remote set-head origin main

git switch -q -c feat/whistle
cat > src/whistle.ts <<'EOF'
export type Whistle = (temperature: number) => void

export const silent: Whistle = () => {}
EOF
commit 190 'feat: add a whistle type'
change src/heater.ts 's/temperature = 20/temperature = 18/'
commit 150 'fix: start at room temperature'
git push -q --set-upstream origin feat/whistle

change src/options.ts 's/^/import type { Whistle } from ".\/whistle.ts"\n\n/; s/  target\?: number\n/  target?: number\n  \/** Called when the water is ready. *\/\n  whistle?: Whistle\n/'
signed=false
commit 95 'feat: accept a whistle'
cat >> README.md <<'EOF'

```ts
await new Kettle({ whistle: () => console.log('tea!') }).boil()
```
EOF
signed=true
commit 40 'docs: show how to whistle'
change src/lid.ts 's/  toggle/  close() {\n    this.open = false\n  }\n\n  toggle/'
signed=false
commit 22 'feat: close the lid'

# What isn't committed yet.
change README.md 's/Boils water\./Boils water, and tells you when it is done./'
cat > src/format.ts <<'EOF'
export function celsius(value: number) {
  return `${Math.round(value)}°C`
}

export function fahrenheit(value: number) {
  return `${Math.round(value * 1.8 + 32)}°F`
}
EOF
change src/heater.ts 's/this.temperature \+= this.#power/this.temperature = Math.min(100, this.temperature + this.#power)/; s/  off\(\)/  get busy() {\n    return this.#power > 0\n  }\n\n  off()/'
change src/kettle.ts 's/target \?\? 100/target ?? 96/; s/    this.#heater.off\(\)\n/    this.#heater.off()\n    this.#whistle(this.temperature)\n/'
change src/lid.ts 's/open = false\n\n/open = false\n  readonly material = "steel"\n\n/'
change src/options.ts 's/  target\?: number\n/  target?: number\n  \/** Watts to heat with. *\/\n  power?: number\n/'
cat > src/timer.ts <<'EOF'
export function wait(ms: number, signal?: AbortSignal) {
  return new Promise((resolve, reject) => {
    signal?.addEventListener('abort', reject, { once: true })
    setTimeout(resolve, ms)
  })
}
EOF
cat >> src/whistle.ts <<'EOF'

export const loud: Whistle = temperature => {
  console.log(`Ready at ${temperature}°C!`)
}
EOF
cat >> test/format.test.ts <<'EOF'

test('rounds', () => {
  assert.equal(celsius(99.6), '100°C')
})
EOF
cat >> test/kettle.test.ts <<'EOF'

test('whistles once it is ready', async () => {
  const heard: number[] = []
  await new Kettle({ whistle: t => heard.push(t) }).boil()
  assert.deepEqual(heard, [100])
})
EOF
