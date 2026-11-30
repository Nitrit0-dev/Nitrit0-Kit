import { test } from 'node:test'
import assert from 'node:assert/strict'
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { carpetasHabituales } from '../src/antivirus/main/habituales.ts'

test('quita lo que no existe y marca como vacía la que solo tiene desktop.ini', () => {
  const d = mkdtempSync(join(tmpdir(), 'nit-habituales-'))
  try {
    mkdirSync(join(d, 'llena')); writeFileSync(join(d, 'llena', 'a.txt'), 'a')
    mkdirSync(join(d, 'inicio')); writeFileSync(join(d, 'inicio', 'Desktop.ini'), '')
    writeFileSync(join(d, 'archivo'), '')
    const r = carpetasHabituales(['llena', 'inicio', 'no-esta', 'archivo'].map((n) => ({ nombre: n, ruta: join(d, n) })))
    assert.deepEqual(r.map((c) => [c.nombre, c.vacia]), [['llena', false], ['inicio', true]])
  } finally { rmSync(d, { recursive: true, force: true }) }
})
