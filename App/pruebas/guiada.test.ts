import { test } from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { join } from 'node:path'

// El motor de la puesta a punto guiada, en un kit temporal: no toca el registro real, los planes de energía ni borra nada.
test('puesta a punto guiada: aplica solo lo elegido y se deshace', { skip: process.platform !== 'win32' }, () => {
  const r = spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', join(import.meta.dirname, 'guiada.ps1')], { encoding: 'utf8', timeout: 180000 })
  assert.equal(r.status, 0, `${r.stdout}\n${r.stderr}`)
})
