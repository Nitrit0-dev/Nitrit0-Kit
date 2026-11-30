import { test } from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { setTimeout as dormir } from 'node:timers/promises'
import { argumentosGrabar, crearTanda, emparejar, fraseTanda, validarGrabado, type EventoUsb, type Lanzar, type Resumen, type UsbPedido } from '../src/clonador/main/tanda.ts'
import { q } from '../src/clonador/main/comillas.ts'

const pedido = (disco: number): UsbPedido => ({ disco, id: `ID${disco}`, bytes: 16e9, serie: `S${disco}` })

// Un «lanzar» de mentira: guarda por disco cómo mandarle líneas y terminarlo
function falso() {
  const procesos = new Map<number, { linea: (l: string) => void; fin: (c: number | null) => void; cortado: boolean }>()
  const orden: number[] = []
  const lanzar: Lanzar = (p, linea, fin) => {
    const x = { linea, fin, cortado: false }
    procesos.set(p.disco, x); orden.push(p.disco)
    return { cortar: () => { x.cortado = true } }
  }
  const bien = (disco: number) => { procesos.get(disco)!.linea('##USBOK##'); procesos.get(disco)!.fin(0) }
  return { lanzar, procesos, orden, bien }
}
function montar(n: number, opciones?: Parameters<typeof crearTanda>[4], lanzar?: Lanzar) {
  const f = falso(), eventos: EventoUsb[] = [], acabadas: Resumen[] = []
  const tanda = crearTanda(Array.from({ length: n }, (_, i) => pedido(i + 1)), lanzar ?? f.lanzar, (e) => eventos.push(e), (r) => acabadas.push(r), opciones)
  const ultimo = (disco: number) => eventos.filter((e) => e.disco === disco).at(-1)!
  return { ...f, tanda, eventos, acabadas, ultimo }
}

test('tanda: cuatro a la vez y el quinto entra al acabar uno', () => {
  const t = montar(6)
  assert.deepEqual(t.orden, [1, 2, 3, 4])
  assert.equal(t.ultimo(5).estado, 'espera')
  t.bien(2)
  assert.deepEqual(t.orden, [1, 2, 3, 4, 5])
  assert.equal(t.ultimo(2).estado, 'correcto')
  for (const d of [1, 3, 4, 5, 6]) t.bien(d)
  assert.deepEqual(t.acabadas, [{ correctos: 6, fallidos: 0, cancelados: 0 }])
})

test('tanda: como mucho ocho aunque se pidan veinte, y al menos uno', () => {
  for (const [pedidos, aLaVez, espera] of [[12, 20, 8], [3, 0, 1]]) {
    const t = montar(pedidos, { aLaVez, esperaCorteMs: 1 })
    assert.equal(t.orden.length, espera)
    t.tanda.cancelar()   // sin dejar temporizadores de 3 minutos vivos
  }
})

test('tanda: uno que falla da su motivo y los demás siguen', () => {
  const t = montar(2)
  t.procesos.get(1)!.linea('##USBERROR##error al escribir')
  t.procesos.get(1)!.fin(1)
  assert.equal(t.ultimo(1).estado, 'fallo')
  assert.equal(t.ultimo(1).motivo, 'error al escribir')
  assert.equal(t.ultimo(2).estado, 'grabando')
  t.bien(2)
  assert.deepEqual(t.acabadas, [{ correctos: 1, fallidos: 1, cancelados: 0 }])
})

test('tanda: código 0 sin ##USBOK## no es correcto', () => {
  const t = montar(1)
  t.procesos.get(1)!.fin(0)
  assert.equal(t.ultimo(1).estado, 'fallo')
  assert.match(t.ultimo(1).motivo!, /sin confirmar/)
})

test('tanda: si no se puede lanzar, falla ese y sigue', () => {
  const t = montar(2, undefined, (p, linea, fin) => {
    if (p.disco === 1) throw new Error('no se pudo abrir PowerShell')
    queueMicrotask(() => { linea('##USBOK##'); fin(0) })
    return { cortar() {} }
  })
  assert.equal(t.ultimo(1).motivo, 'no se pudo abrir PowerShell')
  return dormir(5).then(() => assert.deepEqual(t.acabadas, [{ correctos: 1, fallidos: 1, cancelados: 0 }]))
})

test('tanda: sin avance se corta, «no responde» y entra el siguiente aunque el proceso no muera', async () => {
  const t = montar(2, { aLaVez: 1, sinAvanceMs: 30, esperaCorteMs: 10 })
  await dormir(80)
  assert.equal(t.procesos.get(1)!.cortado, true)
  assert.equal(t.ultimo(1).estado, 'fallo')
  assert.equal(t.ultimo(1).motivo, 'no responde')
  assert.ok(t.orden.includes(2))
  t.bien(2); t.procesos.get(1)!.linea('##USBOK##'); t.procesos.get(1)!.fin(0)   // llega tarde
  assert.equal(t.ultimo(1).estado, 'fallo')
  assert.deepEqual(t.acabadas, [{ correctos: 1, fallidos: 1, cancelados: 0 }])
})

test('tanda: mientras llegan líneas no se corta', async () => {
  const t = montar(1, { sinAvanceMs: 60, esperaCorteMs: 10 })
  for (let i = 0; i < 6; i++) { await dormir(20); t.procesos.get(1)!.linea(`##USB##cuerpo ${i}.0`) }
  assert.equal(t.procesos.get(1)!.cortado, false)
  t.bien(1)
})

test('tanda: cancelar corta todo, no lanza más y avisa del final una sola vez', async () => {
  const t = montar(6, { esperaCorteMs: 10 })
  t.tanda.cancelar(); t.tanda.cancelar()
  assert.deepEqual([...t.procesos.values()].map((p) => p.cortado), [true, true, true, true])
  assert.equal(t.ultimo(6).estado, 'cancelado')
  t.procesos.get(1)!.fin(1)
  await dormir(40)
  assert.equal(t.orden.length, 4)
  for (let d = 1; d <= 6; d++) assert.equal(t.ultimo(d).estado, 'cancelado')
  assert.deepEqual(t.acabadas, [{ correctos: 0, fallidos: 0, cancelados: 6 }])
})

test('tanda: el que ya había confirmado antes de cancelar sigue siendo correcto', () => {
  const t = montar(1)
  t.procesos.get(1)!.linea('##USBOK##')
  t.tanda.cancelar()
  t.procesos.get(1)!.fin(0)
  assert.equal(t.ultimo(1).estado, 'correcto')
})

test('tanda: el avance llega con punto decimal; con coma se ignora', () => {
  const t = montar(1)
  t.procesos.get(1)!.linea('##USB##cuerpo 45,3')
  assert.equal(t.ultimo(1).pct, undefined)
  t.procesos.get(1)!.linea('##USB##cuerpo 45.3')
  assert.deepEqual([t.ultimo(1).fase, t.ultimo(1).pct], ['cuerpo', 45.3])
  t.procesos.get(1)!.linea('##USBAVISO##saca el pendrive')
  assert.equal(t.ultimo(1).linea, 'saca el pendrive')
  t.bien(1)
})

const buena = () => ({ imagen: 'D:\\isos\\linux.iso', discos: [pedido(3), pedido(4)], comprobar: true, confirmo: 'BORRAR 2 PENDRIVES' })

test('petición: la frase lleva el número y el singular', () => {
  assert.equal(fraseTanda(1), 'BORRAR 1 PENDRIVE')
  assert.equal(fraseTanda(3), 'BORRAR 3 PENDRIVES')
  assert.deepEqual(validarGrabado(buena()), { imagen: 'D:\\isos\\linux.iso', discos: [pedido(3), pedido(4)], comprobar: true })
  assert.ok(validarGrabado({ ...buena(), discos: [pedido(3)], confirmo: 'BORRAR 1 PENDRIVE' }))
  assert.equal(validarGrabado({ ...buena(), discos: [pedido(3)], confirmo: 'BORRAR 1 PENDRIVES' }), null)
})

test('petición: se rechaza lo que no cuadra', () => {
  const malas: unknown[] = [
    null, {},
    ...['linux.iso', '\\\\servidor\\x.iso', 'D:\\a\nb.iso', 'D:\\a"b.iso', `D:\\${'a'.repeat(260)}.iso`, 'D:\\x.zip', 5].map((imagen) => ({ ...buena(), imagen })),
    { ...buena(), discos: [] },
    { ...buena(), discos: [pedido(3), pedido(3)] },
    { ...buena(), discos: [pedido(3), pedido(128)] },
    { ...buena(), discos: [pedido(3), pedido(-1)] },
    { ...buena(), discos: [pedido(3), { ...pedido(4), id: '' }] },
    { ...buena(), discos: [pedido(3), { ...pedido(4), id: 'a\nb' }] },
    { ...buena(), discos: [pedido(3), { ...pedido(4), bytes: 0 }] },
    { ...buena(), discos: [pedido(3), { ...pedido(4), serie: 7 }] },
    { ...buena(), confirmo: 'BORRAR 3 PENDRIVES' },
    { ...buena(), confirmo: undefined }
  ]
  for (const m of malas) assert.equal(validarGrabado(m), null, JSON.stringify(m))
})

test('petición: comprobar solo se quita si se pide', () => {
  assert.equal(validarGrabado({ ...buena(), comprobar: false })!.comprobar, false)
  assert.equal(validarGrabado({ ...buena(), comprobar: undefined })!.comprobar, true)
})

test('motor: los argumentos llevan -Ejecutar y la frase del disco', () => {
  const a = argumentosGrabar("D:\\isos de Juan's\\Ubuntu (copia) ñ.iso", pedido(5), true)
  assert.equal(a, "-Accion Grabar -Imagen 'D:\\isos de Juan''s\\Ubuntu (copia) ñ.iso' -Disco 5 -DiscoId 'ID5' -Bytes 16000000000 -Serie 'S5' -Comprobar -Ejecutar -Confirmo 'BORRAR DISCO 5'")
  assert.doesNotMatch(argumentosGrabar('D:\\a.iso', pedido(5), false), /-Comprobar/)
})

const visto = (Numero: number, d: UsbPedido, Motivo = '') => ({ Numero, Id: d.id, Bytes: d.bytes, Serie: d.serie, Motivo })

test('repetir: se marca el que se reconoce, aunque haya cambiado de número', () => {
  assert.deepEqual(emparejar([pedido(3), pedido(4)], [visto(7, pedido(3)), visto(4, pedido(4)), visto(5, pedido(5))]), { marcados: [7, 4], dudosos: 0 })
})

test('repetir: con dos iguales no se elige ninguno', () => {
  const igual = { ...pedido(3), id: 'GENERICO', serie: '' }
  assert.deepEqual(emparejar([igual], [visto(3, igual), visto(4, igual)]), { marcados: [], dudosos: 1 })
})

test('repetir: si uno igual salió bien, el que queda puede ser ese: a mano', () => {
  const mal = { ...pedido(3), id: 'GENERICO' }, bien = { ...mal, disco: 4 }
  assert.deepEqual(emparejar([mal], [visto(4, bien)], [bien]), { marcados: [], dudosos: 1 })
})

test('repetir: el que ya no está o ahora está bloqueado queda pendiente', () => {
  assert.deepEqual(emparejar([pedido(3), pedido(4)], [visto(4, pedido(4), 'protegido contra escritura')]), { marcados: [], dudosos: 2 })
  assert.deepEqual(emparejar([pedido(3)], [{ ...visto(3, pedido(3)), Bytes: 1 }]), { marcados: [], dudosos: 1 })
})

test('comillas: PowerShell recibe la ruta intacta, también con comillas tipográficas', { skip: process.platform !== 'win32' }, () => {
  const ruta = "D:\\isos de Juan's ‘uno’ ‚dos‛ $env:TEMP `n; (x) ñ.iso"
  assert.equal(q("a'‘’‚‛"), "'a''‘‘’’‚‚‛‛'")
  const r = spawnSync('powershell.exe', ['-NoProfile', '-Command', `[Console]::OutputEncoding = New-Object Text.UTF8Encoding($false); [Console]::Out.Write(${q(ruta)})`], { encoding: 'utf8' })
  assert.equal(r.stdout, ruta)
})
