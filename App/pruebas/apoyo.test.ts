import { test } from 'node:test'
import assert from 'node:assert/strict'
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { mostrarApoyo } from '../src/main/apoyo.ts'

const con = (texto: string | null) => {
  const d = mkdtempSync(join(tmpdir(), 'nit-apoyo-'))
  try { if (texto !== null) writeFileSync(join(d, 'Ajustes.json'), texto, 'utf8'); return mostrarApoyo(d) } finally { rmSync(d, { recursive: true, force: true }) }
}

test('MostrarApoyo manda sobre OcultarPeligro', () => {
  assert.equal(con('{"MostrarApoyo":true,"OcultarPeligro":false}'), true)
  assert.equal(con('{"MostrarApoyo":false,"OcultarPeligro":true}'), false)
})

test('sin MostrarApoyo se comporta como antes: solo en el público', () => {
  assert.equal(con('﻿{"OcultarPeligro":true}'), true)
  assert.equal(con('{"OcultarPeligro":false}'), false)
})

test('sin ajustes legibles no se enseña', () => {
  assert.equal(con(null), false)
  assert.equal(con('{roto'), false)
})
