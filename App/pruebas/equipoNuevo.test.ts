import { test } from 'node:test'
import assert from 'node:assert/strict'
import { PASOS, marcar, marcasDe } from '../src/main/equipoNuevo.ts'

const [WINDOWS, DRIVERS] = PASOS

test('marca, lee y quita la marca de un paso', () => {
  const t = marcar({}, 'PC-1', WINDOWS, 'hecho', 10)
  assert.deepEqual(marcasDe(t, 'PC-1'), { [WINDOWS]: { estado: 'hecho', fecha: 10 } })
  assert.deepEqual(marcasDe(marcar(t, 'PC-1', WINDOWS, null, 20), 'PC-1'), {})
})

test('cada equipo guarda lo suyo, sin distinguir mayúsculas', () => {
  const t = marcar(marcar({}, 'PC-1', WINDOWS, 'hecho', 1), 'PC-2', DRIVERS, 'saltado', 2)
  assert.deepEqual(Object.keys(marcasDe(t, 'pc-1')), [WINDOWS])
  assert.deepEqual(Object.keys(marcasDe(t, 'PC-2')), [DRIVERS])
})

test('un paso desconocido no se guarda', () => {
  assert.deepEqual(marcasDe(marcar({}, 'PC', 'Clonar_Disco.ps1', 'hecho', 1), 'PC'), {})
})

test('un Ajustes.json estropeado no rompe nada', () => {
  for (const roto of [null, 'x', 7, [], { 'PC': 'x' }, { 'PC': { [WINDOWS]: { estado: 'raro', fecha: 'ayer' } } }]) {
    assert.deepEqual(marcasDe(roto, 'PC'), {})
    assert.equal(marcasDe(marcar(roto, 'PC', WINDOWS, 'hecho', 1), 'PC')[WINDOWS]?.estado, 'hecho')
  }
  assert.deepEqual(marcasDe({}, '__proto__'), {})
})
