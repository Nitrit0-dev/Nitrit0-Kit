import { test } from 'node:test'
import assert from 'node:assert/strict'
import { mkdtempSync, rmSync, utimesSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { baseLocal, publicada, vigencia } from '../src/antivirus/main/basesClam.ts'

const cabecera = (fecha: string, version: number) => `ClamAV-VDB:${fecha}:${version}:100:90:x:y:z:1`.padEnd(512, ' ')

test('la base está al día solo si es la última publicada, aunque tenga pocos días', () => {
  const d = mkdtempSync(join(tmpdir(), 'nit-clam-'))
  try {
    writeFileSync(join(d, 'main.cvd'), cabecera('16 Dec 2025 23-18 +0000', 63))
    writeFileSync(join(d, 'daily.cvd'), cabecera('21 Nov 2026 06-27 +0000', 28190))
    utimesSync(join(d, 'daily.cvd'), new Date(), new Date())   // un archivo recién copiado no hace nueva la base
    const ahora = Date.parse('28 Nov 2026 22:00 +0000')
    const vieja = baseLocal(d, ahora)!
    assert.deepEqual([vieja.daily, vieja.main, vieja.dias], [28190, 63, 7])
    assert.match(vieja.fecha, /^21\/11\/2026$/)
    const remota = publicada('1.4.7:63:28195:1795902457:1:90:49192:339')
    assert.deepEqual(remota, { main: 63, daily: 28195 })
    assert.equal(vigencia(vieja, remota), 'atrasada')
    // Tras actualizar, freshclam deja daily.cld junto al .cvd: vale la versión más alta
    writeFileSync(join(d, 'daily.cld'), cabecera('28 Nov 2026 21-42 +0000', 28195))
    const nueva = baseLocal(d, ahora)!
    assert.deepEqual([nueva.daily, nueva.dias], [28195, 0])
    assert.equal(vigencia(nueva, remota), 'al-dia')
    assert.equal(vigencia(nueva, { main: 64, daily: 28195 }), 'atrasada')
    // Sin respuesta del servidor no se afirma nada
    assert.equal(vigencia(nueva, null), 'sin-comprobar')
  } finally { rmSync(d, { recursive: true, force: true }) }
})

test('sin base reconocible o con una respuesta rara no hay estado que dar', () => {
  const d = mkdtempSync(join(tmpdir(), 'nit-clam-'))
  try {
    assert.equal(baseLocal(d), null)
    writeFileSync(join(d, 'daily.cvd'), 'basura')
    writeFileSync(join(d, 'main.cvd'), cabecera('16 Dec 2025 23-18 +0000', 63))
    assert.equal(baseLocal(d), null)
    for (const raro of ['', 'hola', '1.4.7:63', '1.4.7:x:y', '<html>']) assert.equal(publicada(raro), null, raro)
  } finally { rmSync(d, { recursive: true, force: true }) }
})
