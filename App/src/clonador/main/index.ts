import { app, BrowserWindow, dialog, ipcMain, Menu, nativeTheme, powerSaveBlocker, session } from 'electron'
import { pathToFileURL } from 'node:url'
import { basename, dirname, isAbsolute, join, relative, resolve } from 'node:path'
import { existsSync, mkdirSync, readFileSync, statSync, writeFileSync } from 'node:fs'
import { spawn, type ChildProcess } from 'node:child_process'
import os from 'node:os'
import { createHash } from 'node:crypto'
import { abrirApoyo, mostrarApoyo } from '../../main/apoyo'
import { q } from './comillas.ts'
import { argumentosGrabar, crearTanda, validarGrabado, type UsbPedido } from './tanda.ts'

// «Nitrit0 Disk»: app aparte para clonar un disco con Windows (GPT/UEFI) a otro, tocar particiones y grabar pendrives.
// No tiene lógica de borrado propia: llama a los scripts del kit (con huella comprobada) y enseña su salida.
const dev = !app.isPackaged
const quitarBom = (t: string) => t.replace(/^﻿/, '')

function resolverRaiz(): string {
  const inicio = dev ? resolve(app.getAppPath(), '..') : (process.env.PORTABLE_EXECUTABLE_DIR ?? dirname(process.execPath))
  let d = inicio
  for (let i = 0; i < 4; i++) { if (existsSync(join(d, 'Datos', 'kit.id'))) return d; const p = dirname(d); if (p === d) break; d = p }
  return inicio
}
const raiz = resolverRaiz()
const datos = join(raiz, 'Datos')
const sys32 = join(process.env.SystemRoot ?? 'C:\\Windows', 'System32')
const POWERSHELL = join(sys32, 'WindowsPowerShell', 'v1.0', 'powershell.exe')
const TASKKILL = join(sys32, 'taskkill.exe')
const SCRIPT = join(raiz, 'Scripts', 'Mantenimiento', 'Clonar_Disco.ps1')
const PARTICIONES = join(raiz, 'Scripts', 'Particiones_Motor.ps1')   // si el pack no lo lleva, la pestaña no sale
const GRABADOR = join(raiz, 'Scripts', 'Grabar_Motor.ps1')   // lo mismo con «Grabar USB»
if (!dev) app.setPath('userData', join(os.tmpdir(), 'Nitrit0_Cache', 'ElectronClonador'))

// NIT_AUTO y compañía saltan las confirmaciones de Comun.ps1: un entorno sucio no debe poder activarlas.
const entornoLimpio = (): NodeJS.ProcessEnv => { const { NIT_AUTO: _a, NIT_SIN_PREGUNTAS: _s, NIT_AUTO_PRUEBA: _p, NIT_AUTO_PRUEBA_MAX: _m, NIT_AUTO_PRUEBA_CUBRE: _c, NIT_AUTO_FORZAR: _f, NIT_OPT_MODO: _o, NIT_PARTICION: _pt, NIT_PARTICION_FRASE: _pf, ...resto } = process.env; return resto }
const matarArbol = (pid: number | undefined) => {
  if (!pid) return
  try { spawn(TASKKILL, ['/PID', String(pid), '/T', '/F'], { windowsHide: true, stdio: 'ignore' }).on('error', () => { /* ya había terminado */ }).unref() } catch { /* ya había terminado */ }
}

const leerJson = <T,>(ruta: string, por: T): T => { try { return JSON.parse(quitarBom(readFileSync(ruta, 'utf8'))) as T } catch { return por } }
type ModoTema = 'oscuro' | 'claro' | 'sistema'
const modoTema = (): ModoTema => { const a = leerJson<{ Tema?: string; TemaModo?: string }>(join(datos, 'Ajustes.json'), {}); return a.TemaModo === 'sistema' || a.TemaModo === 'claro' || a.TemaModo === 'oscuro' ? a.TemaModo : a.Tema === 'claro' ? 'claro' : 'oscuro' }
const temaEfectivo = (m: ModoTema): 'oscuro' | 'claro' => (m === 'sistema' ? (nativeTheme.shouldUseDarkColors ? 'oscuro' : 'claro') : m)
const colores = { oscuro: { color: '#0F0F10', symbolColor: '#EDEDED' }, claro: { color: '#FFFFFF', symbolColor: '#171717' } }

// ---------- Lista blanca: Comun.ps1 y el script (y lo que cargue) deben figurar en Datos\Integridad.json con su huella ----------
let manifiesto: Map<string, string> | null = null
function motivoBloqueo(ruta: string): string | null {
  const m = comprobarHuella(ruta)
  if (!m) return null
  manifiesto = null   // regenerar la integridad con la app abierta no debe obligar a reiniciarla: se relee una vez antes de bloquear
  return comprobarHuella(ruta)
}
function dependencias(ruta: string, vistos = new Map<string, string>()): string[] {
  try {
    for (const m of readFileSync(ruta, 'utf8').matchAll(/Join-Path \$PSScriptRoot '([^']+\.ps1)'/g)) {
      const d = resolve(dirname(ruta), m[1])
      if (vistos.has(d.toLowerCase()) || vistos.size >= 30 || !existsSync(d)) continue
      vistos.set(d.toLowerCase(), d); dependencias(d, vistos)
    }
  } catch { /* si no se lee, ya lo bloquea la comprobación del propio script */ }
  return [...vistos.values()]
}
function comprobarHuella(ruta: string): string | null {
  try {
    if (!manifiesto) {
      const lista = JSON.parse(quitarBom(readFileSync(join(datos, 'Integridad.json'), 'utf8'))) as { R: string; H?: string }[]
      manifiesto = new Map(lista.filter((x) => x.H).map((x) => [x.R.toLowerCase(), x.H!.toUpperCase()]))
    }
    const esperado = manifiesto.get(relative(raiz, ruta).toLowerCase())
    if (!esperado) return 'no figura en Datos\\Integridad.json'
    return createHash('sha256').update(readFileSync(ruta)).digest('hex').toUpperCase() === esperado ? null : 'su contenido ha cambiado desde que se generó la integridad'
  } catch (err) { return `no se pudo comprobar su integridad (${(err as Error).message})` }
}

// ---------- Ejecución del script ----------
let ventana: BrowserWindow
let marcha: ChildProcess | null = null
let tanda: { cancelar(): void } | null = null   // pendrives grabándose: un proceso por cada uno, fuera de «marcha»
let cerrarAlAcabarTanda = false
const ocupada = () => marcha !== null || tanda !== null
let cancelando = false
let cerrarAlLimpiar = false
let limpiezaPendiente = false
let opActual = ''
const enviar = (canal: string, carga: unknown) => { try { if (!ventana.isDestroyed() && !ventana.webContents.isDestroyed()) ventana.webContents.send(canal, carga) } catch { /* ventana cerrándose */ } }

interface Peticion { extra?: unknown; soloSistema?: unknown;op?: unknown; origen?: unknown; destino?: unknown; origenId?: unknown; destinoId?: unknown; carpeta?: unknown; confirmo?: unknown }
// UniqueId de un disco (formato de Windows: letras, números y símbolos de rutas/GUID); se pasa entre comillas simples tras validarlo
const ID_DISCO = /^[^\r\n\0]{1,200}$/
const esDisco = (n: unknown): n is number => Number.isInteger(n) && (n as number) >= 0 && (n as number) < 128

/** Lo que llega de la interfaz se valida aquí; nada va al script sin pasar por esta función. */
function argumentos(p: Peticion): string | null {
  if (p.op === 'listar') return '-ListarDiscos'
  if (p.op === 'limpiar') return '-LimpiarRestos'
  if (p.op !== 'simular' && p.op !== 'ejecutar') return null
  if (!esDisco(p.origen) || !esDisco(p.destino)) return null
  // Los identificadores únicos son obligatorios: el script comprueba que el disco con ese número sigue siendo el que el técnico vio
  if (typeof p.origenId !== 'string' || typeof p.destinoId !== 'string' || !ID_DISCO.test(p.origenId) || !ID_DISCO.test(p.destinoId)) return null
  let a = `-Origen ${p.origen} -Destino ${p.destino} -OrigenId ${q(p.origenId)} -DestinoId ${q(p.destinoId)}`
  if (p.extra === 'Datos') a += ' -Extra Datos'   // cualquier otro valor = por defecto (Windows)
  if (p.soloSistema === true) a += ' -SoloSistema'
  if (typeof p.carpeta === 'string' && p.carpeta) {
    if (p.carpeta.length > 240 || !isAbsolute(p.carpeta) || /[\r\n"]/.test(p.carpeta)) return null
    a += ` -CarpetaImagen ${q(p.carpeta)}`
  }
  if (p.op === 'ejecutar') {
    if (p.confirmo !== `BORRAR DISCO ${p.destino}`) return null   // la frase se exige también aquí, no solo en la interfaz
    a += ` -Ejecutar -Confirmo ${q(String(p.confirmo))}`
  }
  return a
}

function correr(p: Peticion): { ok: boolean; mensaje: string } {
  if (ocupada()) return { ok: false, mensaje: 'Ya hay una operación en marcha.' }
  const args = argumentos(p)
  if (!args) return { ok: false, mensaje: 'Petición no válida.' }
  if (!existsSync(SCRIPT)) return { ok: false, mensaje: 'Este pack no lleva Clonar_Disco.ps1 (el clonado es solo del pack personal).' }
  return lanzar(SCRIPT, args, String(p.op), {})
}

// ---------- Particiones: aquí solo pasan operaciones conocidas y datos con forma válida; lo que se puede tocar lo decide el motor ----------
const OPERACIONES = ['enlinea', 'inicializar', 'crear', 'formatear', 'borrar', 'letra', 'activa', 'ampliar', 'encoger', 'recuperacion', 'comprobar']
function particiones(p: { accion?: unknown; pedido?: Record<string, unknown>; confirmo?: unknown }): { ok: boolean; mensaje: string } {
  if (ocupada()) return { ok: false, mensaje: 'Ya hay una operación en marcha.' }
  if (!existsSync(PARTICIONES)) return { ok: false, mensaje: 'Este pack no lleva Particiones_Motor.ps1.' }
  if (p.accion === 'mapa') return lanzar(PARTICIONES, '-Accion Mapa', 'particiones-mapa', {})
  const ped = p.pedido
  if ((p.accion !== 'plan' && p.accion !== 'aplicar') || !ped || !OPERACIONES.includes(String(ped.op)) || !esDisco(ped.disco)) return { ok: false, mensaje: 'Petición no válida.' }
  const entero = (n: unknown) => (Number.isSafeInteger(n) && (n as number) >= 0 ? (n as number) : 0)
  const texto = (t: unknown, max: number) => (typeof t === 'string' && !/[\x00-\x1f]/.test(t) ? t.slice(0, max) : '')
  if (typeof ped.discoId !== 'string' || !ID_DISCO.test(ped.discoId)) return { ok: false, mensaje: 'Petición no válida.' }
  // Un tamaño que no cabe en un entero no puede acabar en 0, que para el motor es «todo»
  if (ped.bytes !== undefined && entero(ped.bytes) !== ped.bytes) return { ok: false, mensaje: 'Tamaño no válido.' }
  const limpio = { op: ped.op, disco: ped.disco, discoId: ped.discoId, offset: entero(ped.offset), bytes: entero(ped.bytes), sistema: texto(ped.sistema, 8), etiqueta: texto(ped.etiqueta, 32), letra: texto(ped.letra, 1), estilo: texto(ped.estilo, 3), tipo: texto(ped.tipo, 12), forzar: ped.forzar === true, sinHibernacion: ped.sinHibernacion === true, sinPuntos: ped.sinPuntos === true }
  const entorno: Record<string, string> = { NIT_PARTICION: JSON.stringify(limpio) }
  if (p.accion === 'plan') return lanzar(PARTICIONES, '-Accion Operar', 'particiones-plan', entorno)
  const frase = texto(p.confirmo, 60)
  if (!frase) return { ok: false, mensaje: 'Falta la confirmación.' }
  return lanzar(PARTICIONES, '-Accion Operar -Ejecutar', 'particiones-aplicar', { ...entorno, NIT_PARTICION_FRASE: frase })
}

// Comprueba las huellas y prepara la orden de PowerShell para un script del kit
function ordenKit(script: string, args: string): { error: string } | { orden: string } {
  const comun = join(raiz, 'Scripts', 'Comun.ps1')
  for (const r of [comun, script, ...dependencias(script)]) {
    const m = motivoBloqueo(r)
    if (m) return { error: `Error crítico: no se ejecuta ${basename(r)} porque ${m}. Si has cambiado el kit, ejecuta Regenerar_Integridad.ps1; si no, revisa el kit antes de usarlo.` }
  }
  // La orden va en el propio -Command: no se escribe ningún .ps1 temporal que se pueda cambiar antes de correr como administrador
  return { orden: `try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false) } catch { }; $env:NIT_EJEC='1'; . ${q(comun)}; Initialize-Kit ${q(raiz)}; $m = Test-ScriptAutorizado ${q(script)}; if ($m) { Write-Output ('Error: no se ejecuta: ' + $m); exit 1 }; $global:LASTEXITCODE = 0; & ${q(script)} ${args}; exit $LASTEXITCODE` }
}
const arrancar = (orden: string, extra: Record<string, string>) => spawn(POWERSHELL, ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-Command', orden], { cwd: os.tmpdir(), env: { ...entornoLimpio(), ...extra, NIT_RAIZ: raiz, NIT_TWIN: '1' }, windowsHide: true, stdio: ['ignore', 'pipe', 'pipe'] })

/** Reparte la salida en líneas (sin las vacías ni el CLIXML de PowerShell) y avisa del final una sola vez. */
function escuchar(proc: ReturnType<typeof arrancar>, linea: (l: string) => void, alFin: (codigo: number | null) => void, marcaError: string) {
  const restos = ['', '']
  let acabado = false
  const repartir = (l: string) => { if (!/^\W{0,3}#< CLIXML/.test(l) && !/^\W{0,3}<Objs /.test(l) && l.trim()) linea(l) }
  const alimentar = (i: 0 | 1) => (t: string) => { if (acabado) return; const partes = (restos[i] + t).split(/\r?\n/); restos[i] = partes.pop() ?? ''; partes.forEach(repartir) }
  proc.stdout!.setEncoding('utf8').on('data', alimentar(0))
  proc.stderr!.setEncoding('utf8').on('data', alimentar(1))
  const fin = (codigo: number | null) => {
    if (acabado) return
    restos.forEach((r) => { if (r) repartir(r) })
    acabado = true
    proc.stdout!.destroy(); proc.stderr!.destroy()
    alFin(codigo)
  }
  proc.on('error', (e) => { repartir(`${marcaError}no se pudo lanzar PowerShell: ${e.message}`); fin(null) })
  proc.on('close', fin)
  proc.once('exit', (c) => { setTimeout(() => fin(c), 1500) })   // un hijo que hereda las tuberías puede impedir 'close'
}

function lanzar(script: string, args: string, operacion: string, extra: Record<string, string>): { ok: boolean; mensaje: string } {
  const o = ordenKit(script, args)
  if ('error' in o) return { ok: false, mensaje: o.error }
  const proc = arrancar(o.orden, extra)
  marcha = proc; cancelando = false
  opActual = operacion
  // Un clonado dura horas: si el equipo se suspende a mitad, el destino queda a medias. Solo mientras clona o simula.
  const bloqueoSuspension = ['simular', 'ejecutar', 'particiones-aplicar'].includes(operacion) ? powerSaveBlocker.start('prevent-app-suspension') : -1
  const linea = (l: string) => {
    if (operacion.startsWith('usb-')) {   // «Grabar USB» tiene sus propios canales: nada suyo va al registro del clonado
      const u = /^##(USBDISCOS|USBIMAGEN|USBERROR)##(.+)$/.exec(l.trim())
      if (!u) { if (l.includes('no se ejecuta')) enviar('usb:error', l.trim()); return }
      if (u[1] === 'USBERROR') { enviar('usb:error', u[2]); return }
      try { enviar(u[1] === 'USBDISCOS' ? 'usb:discos' : 'usb:imagen', JSON.parse(u[2])) } catch { /* línea cortada */ }
      return
    }
    const d = /^##DISCOS##(.+)$/.exec(l.trim())
    if (d) { try { enviar('clon:discos', JSON.parse(d[1])) } catch { /* línea cortada */ } return }
    const pro = /^##PROGRESO##/.test(l.trim()); if (pro) return
    const esp = /^##ESPERA##(.*)$/.exec(l.trim()); if (esp) { enviar('clon:espera', esp[1]); return }   // un disco se ha soltado (vacío = ya no se espera)
    const pt = /^##PART##(.+)$/.exec(l.trim())
    if (pt) { try { enviar('part:evento', JSON.parse(pt[1])) } catch { /* línea cortada */ } return }
    const av = /^##AVANCE##(\d{1,3}(?:\.\d)?)$/.exec(l.trim()); if (av) { if (Number(av[1]) <= 100) enviar('clon:avance', Number(av[1])); return }
    const pl = /^##PLAN##(.+)$/.exec(l.trim())
    if (pl) { try { if (pl[1].length < 100000) enviar('clon:plan', JSON.parse(pl[1])) } catch { /* línea cortada */ } return }
    const fase = /\b([1-6])\/6\b/.exec(l); if (fase) enviar('clon:fase', Number(fase[1]))   // el script marca cada paso como «N/6»
    enviar('clon:linea', l)
  }
  // Un clonado largo es normal (horas), pero no infinito: pasado el tope se corta el árbol entero para no dejar la app bloqueada.
  // El de verdad tiene 24 h: capturar y aplicar admiten 6 h cada uno en el script, y un disco mecánico grande pasa de 8.
  // Cortar un cambio de particiones a medias es peor que esperar: ese no tiene tope
  // La lista y el mapa se leen solos al abrir: un disco o USB que falla cuelga Windows y no puede dejar la app esperando horas
  const minutos = operacion === 'ejecutar' ? 24 * 60 : operacion === 'limpiar' ? 10 : ['particiones-mapa', 'listar', 'usb-listar', 'usb-examinar'].includes(operacion) ? 2 : 8 * 60
  const reloj = operacion === 'particiones-aplicar' ? undefined : setTimeout(() => {
    cancelando = true; matarArbol(proc.pid)
    if (operacion.startsWith('usb-')) enviar('usb:error', 'Windows no responde: desconecta el disco o pendrive que falle y vuelve a leer.')
    else enviar('clon:linea', 'Error: la operación tardaba demasiado y se ha cortado.')
  }, minutos * 60 * 1000)
  escuchar(proc, linea, (codigo) => {
    clearTimeout(reloj); marcha = null
    if (bloqueoSuspension >= 0) powerSaveBlocker.stop(bloqueoSuspension)
    const cortado = cancelando
    // Contrato de los scripts: 0 bien, 1 error, 2 cancelado
    enviar('clon:fin', { op: operacion, codigo, cancelado: cortado || codigo === 2 })
    // Un proceso matado no ejecuta su «finally»: se deshace lo que deja (instantáneas, imagen temporal, registro cargado, servicio parado)
    if (cortado && (operacion === 'simular' || operacion === 'ejecutar')) {
      limpiezaPendiente = true   // ya no hay proceso, pero cerrar ahora dejaría los restos: ver «close»
      setTimeout(() => {
        enviar('clon:linea', 'Limpiando lo que dejó el corte…')
        const r = correr({ op: 'limpiar' })
        if (r.ok) return
        limpiezaPendiente = false
        if (cerrarAlLimpiar) { app.exit(0); return }
        enviar('clon:linea', `No se pudo limpiar: ${r.mensaje}`); enviar('clon:fin', { op: 'limpiar', codigo: 1, cancelado: false })
      }, 800)
    } else {
      if (operacion === 'limpiar') limpiezaPendiente = false
      if (cerrarAlLimpiar) app.exit(0)
    }
  }, operacion.startsWith('usb-') ? '##USBERROR##' : 'Error: ')
  return { ok: true, mensaje: '' }
}

// ---------- Grabar USB: la lista y la imagen van por «lanzar»; grabar, un motor por pendrive ----------
const RUTA_LOCAL = /^[A-Za-z]:\\[^\r\n"\0]{1,257}$/
function grabar(p: { accion?: unknown; imagen?: unknown }): { ok: boolean; mensaje: string } {
  if (ocupada()) return { ok: false, mensaje: 'Ya hay una operación en marcha.' }
  if (!existsSync(GRABADOR)) return { ok: false, mensaje: 'Este pack no lleva Grabar_Motor.ps1.' }
  const ruta = typeof p.imagen === 'string' && RUTA_LOCAL.test(p.imagen) ? p.imagen : ''
  if (p.imagen !== undefined && !ruta) return { ok: false, mensaje: 'La imagen tiene que estar en un disco de este equipo, no en la red.' }
  if (p.accion === 'listar') return lanzar(GRABADOR, `-Accion Listar${ruta ? ` -Imagen ${q(ruta)}` : ''}`, 'usb-listar', {})
  if (p.accion === 'examinar' && ruta) return lanzar(GRABADOR, `-Accion Examinar -Imagen ${q(ruta)}`, 'usb-examinar', {})
  const v = p.accion === 'grabar' ? validarGrabado(p) : null
  if (!v) return { ok: false, mensaje: 'Petición no válida.' }
  const previa = ordenKit(GRABADOR, '-Accion Listar')   // si las huellas fallan, se dice una vez y no en cada pendrive
  if ('error' in previa) return { ok: false, mensaje: previa.error }
  const unPendrive = (d: UsbPedido, linea: (l: string) => void, alFin: (c: number | null) => void) => {
    const o = ordenKit(GRABADOR, argumentosGrabar(v.imagen, d, v.comprobar))
    if ('error' in o) throw new Error(o.error)
    const proc = arrancar(o.orden, {})
    escuchar(proc, linea, alFin, '##USBERROR##')
    return { cortar: () => matarArbol(proc.pid) }
  }
  const despierto = powerSaveBlocker.start('prevent-app-suspension')
  let terminada = false
  const nueva = crearTanda(v.discos, unPendrive, (e) => enviar('usb:evento', e), (r) => {
    terminada = true; tanda = null; powerSaveBlocker.stop(despierto)
    enviar('usb:fin', r)
    if (cerrarAlAcabarTanda) app.exit(0)
  })
  if (!terminada) tanda = nueva   // si ningún motor llegó a arrancar, ya ha acabado
  return { ok: true, mensaje: '' }
}

// ---------- Ventana ----------
function crearVentana() {
  const t = temaEfectivo(modoTema())
  ventana = new BrowserWindow({
    width: 1060, height: 780, minWidth: 780, minHeight: 560, backgroundColor: t === 'claro' ? '#FAFAFA' : '#141415', title: 'Nitrit0 Disk',
    icon: app.isPackaged ? join(process.resourcesPath, 'icono-clonador.ico') : join(__dirname, '../../../build/icono-clonador.ico'),
    titleBarStyle: 'hidden', titleBarOverlay: { ...colores[t], height: 40 },
    webPreferences: { preload: join(__dirname, '../preload/index.js'), contextIsolation: true, sandbox: true }
  })
  nativeTheme.on('updated', () => { if (modoTema() === 'sistema' && !ventana.isDestroyed()) ventana.setTitleBarOverlay({ ...colores[temaEfectivo('sistema')], height: 40 }) })
  // Cerrar a mitad de un clonado deja el destino a medias: se pregunta antes y se corta el árbol de procesos
  ventana.on('close', (ev) => {
    const avisarCierre = () => enviar('clon:linea', 'Limpiando antes de cerrar: la ventana se cierra sola en cuanto acabe.')
    if (cerrarAlLimpiar || limpiezaPendiente) { ev.preventDefault(); cerrarAlLimpiar = true; avisarCierre(); return }
    if (tanda) {
      ev.preventDefault()
      if (cerrarAlAcabarTanda) return   // ya se está cortando: se cierra sola
      void dialog.showMessageBox(ventana, { type: 'warning', buttons: ['Seguir', 'Cancelar y cerrar'], defaultId: 0, cancelId: 0, title: 'Grabando', message: 'Hay pendrives grabándose.', detail: 'Si cierras, los que no hayan terminado quedarán inservibles hasta volver a grabarlos.' })
        .then((r) => {
          if (r.response !== 1) return
          if (!tanda) { app.exit(0); return }   // terminó mientras se preguntaba
          cerrarAlAcabarTanda = true; tanda.cancelar()
        })
      return
    }
    if (!marcha || !['ejecutar', 'simular', 'particiones-aplicar'].includes(opActual)) return   // leer discos o limpiar restos no merece la pregunta
    ev.preventDefault()
    if (opActual === 'particiones-aplicar') {   // cortar un cambio de particiones puede dejar el disco mal: no se ofrece
      void dialog.showMessageBox(ventana, { type: 'warning', buttons: ['Seguir'], title: 'Operación en marcha', message: 'Se están cambiando particiones.', detail: 'Espera a que termine: cortarlo puede dejar el disco sin acceso.' })
      return
    }
    void dialog.showMessageBox(ventana, { type: 'warning', buttons: ['Seguir', 'Cancelar y cerrar'], defaultId: 0, cancelId: 0, title: 'Operación en marcha', message: 'Hay un clonado en marcha.', detail: 'Si lo cortas, el disco destino puede quedar a medias y habrá que repetir el clonado. El disco origen no se modifica.' })
      .then((r) => {
        if (r.response !== 1) return
        if (!marcha && !limpiezaPendiente) { app.exit(0); return }   // terminó mientras se preguntaba
        cerrarAlLimpiar = true; avisarCierre()
        if (!limpiezaPendiente) { cancelando = true; matarArbol(marcha?.pid) }   // si ya se está limpiando, no se corta la limpieza
      })
  })
  ventana.webContents.setWindowOpenHandler(() => ({ action: 'deny' }))
  const propia = dev && process.env.ELECTRON_RENDERER_URL ? process.env.ELECTRON_RENDERER_URL : pathToFileURL(join(__dirname, '../renderer/index.html')).href
  const esPropia = (url: string) => { try { const a = new URL(url), b = new URL(propia); return a.protocol === b.protocol && a.host === b.host && a.pathname === b.pathname } catch { return false } }
  ventana.webContents.on('will-navigate', (ev, url) => { if (!esPropia(url)) ev.preventDefault() })
  if (!dev) Menu.setApplicationMenu(null)
  if (dev && process.env.ELECTRON_RENDERER_URL) void ventana.loadURL(process.env.ELECTRON_RENDERER_URL)
  else void ventana.loadFile(join(__dirname, '../renderer/index.html'))
  const captura = dev ? process.env.NITRIT0_CAPTURA : undefined
  if (captura) {
    ventana.webContents.once('did-finish-load', () => setTimeout(async () => {
      writeFileSync(captura, (await ventana.webContents.capturePage()).toPNG()); app.quit()
    }, Number(process.env.NITRIT0_ESPERA ?? 6) * 1000))
  }
}

const deMiVentana = (f: Electron.WebFrameMain | null) => f !== null && !!ventana && !ventana.isDestroyed() && f === ventana.webContents.mainFrame
const handle = (canal: string, fn: Parameters<typeof ipcMain.handle>[1]) => ipcMain.handle(canal, (e, ...a) => { if (!deMiVentana(e.senderFrame)) throw new Error('Origen no permitido'); return fn(e, ...a) })
const soloPortapapeles = (permiso: string) => permiso === 'clipboard-sanitized-write'
function cerrarPermisos() { session.defaultSession.setPermissionRequestHandler((_w, permiso, cb) => cb(soloPortapapeles(permiso))); session.defaultSession.setPermissionCheckHandler((_w, permiso) => soloPortapapeles(permiso)) }

if (!dev && !app.requestSingleInstanceLock()) app.quit()
else {
  app.on('second-instance', () => { if (ventana) { if (ventana.isMinimized()) ventana.restore(); ventana.focus() } })
  app.whenReady().then(() => {
    cerrarPermisos()
    handle('donar', () => { if (mostrarApoyo(datos)) abrirApoyo() })
    handle('estado', () => ({ apoyo: mostrarApoyo(datos), tema: modoTema(), hayScript: existsSync(SCRIPT), hayParticiones: existsSync(PARTICIONES), hayGrabador: existsSync(GRABADOR), kit: existsSync(join(datos, 'kit.id')) }))
    handle('correr', (_e, p: Peticion) => correr(p ?? {}))
    handle('cancelar', () => { if (opActual === 'particiones-aplicar') return; cancelando = true; matarArbol(marcha?.pid) })
    handle('particiones', (_e, p) => particiones(p ?? {}))
    handle('grabar', (_e, p) => grabar(p ?? {}))
    handle('cancelarGrabado', () => { tanda?.cancelar() })
    handle('elegirImagen', async () => {
      const r = await dialog.showOpenDialog(ventana, { title: 'Imagen para grabar en los pendrives', properties: ['openFile'], filters: [{ name: 'Imágenes de disco', extensions: ['iso', 'img', 'bin'] }] })
      return r.canceled ? '' : r.filePaths[0] ?? ''
    })
    handle('guardarRegistro', (_e, lineas: unknown) => {
      if (!Array.isArray(lineas) || lineas.length > 20000 || lineas.some((l) => typeof l !== 'string')) throw new Error('Registro no válido.')
      const d = new Date(), p2 = (n: number) => String(n).padStart(2, '0')
      const nombre = `Clonado_${d.getFullYear()}${p2(d.getMonth() + 1)}${p2(d.getDate())}_${p2(d.getHours())}${p2(d.getMinutes())}${p2(d.getSeconds())}.txt`
      const carpeta = existsSync(join(datos, 'kit.id')) ? join(datos, 'Informes') : join(os.tmpdir(), 'Nitrit0_Cache')   // nunca se crea Datos en una unidad ajena
      mkdirSync(carpeta, { recursive: true })
      const ruta = join(carpeta, nombre)
      writeFileSync(ruta, '﻿' + (lineas as string[]).join('\r\n'), 'utf8')
      return ruta
    })
    handle('carpeta', async () => {
      const r = await dialog.showOpenDialog(ventana, { title: 'Carpeta para la imagen temporal (otro disco con sitio libre)', properties: ['openDirectory', 'createDirectory'] })
      if (r.canceled || !r.filePaths[0]) return ''
      try { return statSync(r.filePaths[0]).isDirectory() ? r.filePaths[0] : '' } catch { return '' }
    })
    crearVentana()
  })
  app.on('window-all-closed', () => { tanda?.cancelar(); if (marcha) matarArbol(marcha.pid); app.quit() })
}
