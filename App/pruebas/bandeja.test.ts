import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { HERRAMIENTAS_BANDEJA, SCRIPTS_BANDEJA, plantillaBandeja, type AccionesBandeja, type DatosBandeja } from '../src/main/bandeja.ts'

const base: DatosBandeja = { tecnico: false, perfiles: [{ id: 'juego', texto: 'Juego', activo: true }], memoriaAuto: false, antivirus: false, herramientas: [] }
const nada = new Proxy({}, { get: () => () => {} }) as AccionesBandeja
const rotulos = (d: Partial<DatosBandeja>) => plantillaBandeja({ ...base, ...d }, nada).map((x) => x.label).filter(Boolean)

test('modo sencillo: menú corto, sin «Técnico» y sin antivirus si el pack no lo lleva', () => {
  assert.deepEqual(rotulos({}), ['Abrir Nitrit0 Total Repair', 'Perfil de uso', 'Diagnóstico rápido (solo lectura)', 'Comprobar internet', 'Limpiar temporales…', 'Memoria', 'Salir'])
})

test('modo técnico: añade «Técnico» antes de «Salir» y solo las herramientas presentes', () => {
  assert.deepEqual(rotulos({ tecnico: true, antivirus: true }).slice(-3), ['Revisar archivos (Verdict)', 'Técnico', 'Salir'])
  const sub = (herramientas: string[]) => (plantillaBandeja({ ...base, tecnico: true, herramientas }, nada).find((x) => x.label === 'Técnico')!.submenu as { label?: string }[]).map((x) => x.label).filter(Boolean)
  assert.equal(sub([]).length, 4)
  assert.deepEqual(sub(['WizTree']).slice(4), ['WizTree'])
})

test('todo lo que pide la bandeja existe en el catálogo', () => {
  const ids = new Set((JSON.parse(readFileSync(new URL('../datos/herramientas.json', import.meta.url), 'utf8').replace(/^﻿/, '')).elementos as { id: string }[]).map((e) => e.id))
  for (const id of [...Object.values(SCRIPTS_BANDEJA), ...HERRAMIENTAS_BANDEJA, 'LimpiarTemporalesEquipo.ps1']) assert.ok(ids.has(id), id)
})
