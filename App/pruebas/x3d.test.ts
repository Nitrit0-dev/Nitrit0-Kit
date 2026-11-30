import { test } from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { join } from 'node:path'

// Ryzen X3D: detección y modo Juego del optimizador, con todo lo que cambia el equipo de mentira.
test('procesadores X3D: plan Equilibrado y grabación de juegos sin tocar', { skip: process.platform !== 'win32' }, () => {
  const r = spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', join(import.meta.dirname, 'x3d.ps1')], { encoding: 'utf8', timeout: 60000 })
  assert.equal(r.status, 0, `${r.stdout}\n${r.stderr}`)
})
