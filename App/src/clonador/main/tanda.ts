// La cola de «Grabar USB»: un motor por pendrive, unos pocos a la vez. Sin Electron ni node, para poder probarla sola
// y porque la pestaña también usa de aquí la frase de confirmación.
import { q } from './comillas.ts'

export type EstadoUsb = 'espera' | 'grabando' | 'correcto' | 'fallo' | 'cancelado'
export type Fase = 'limpiar' | 'cuerpo' | 'inicio' | 'comprobar'
export interface UsbPedido { disco: number; id: string; bytes: number; serie: string }
export interface EventoUsb { disco: number; estado: EstadoUsb; fase?: Fase; pct?: number; motivo?: string; linea?: string }
export interface Resumen { correctos: number; fallidos: number; cancelados: number }
export type Lanzar = (p: UsbPedido, alLinea: (l: string) => void, alFin: (codigo: number | null) => void) => { cortar(): void }

export function crearTanda(pedidos: UsbPedido[], lanzar: Lanzar, avisar: (e: EventoUsb) => void, acabar: (r: Resumen) => void,
  opciones: { aLaVez?: number; sinAvanceMs?: number; esperaCorteMs?: number } = {}): { cancelar(): void } {
  const aLaVez = Math.min(8, Math.max(1, opciones.aLaVez ?? 4))
  const sinAvanceMs = opciones.sinAvanceMs ?? 180000, esperaCorteMs = opciones.esperaCorteMs ?? 10000
  const cola = [...pedidos]
  const cortes = new Set<() => void>()   // los que están grabando
  const resumen: Resumen = { correctos: 0, fallidos: 0, cancelados: 0 }
  let cancelada = false, acabada = false

  const apuntar = (disco: number, estado: 'correcto' | 'fallo' | 'cancelado', motivo?: string) => {
    resumen[estado === 'correcto' ? 'correctos' : estado === 'fallo' ? 'fallidos' : 'cancelados']++
    avisar({ disco, estado, motivo })
  }
  const seguir = () => {
    while (!cancelada && cola.length && cortes.size < aLaVez) empezar(cola.shift()!)
    if (!acabada && !cortes.size && !cola.length) { acabada = true; acabar(resumen) }
  }
  function empezar(p: UsbPedido) {
    let hecho = false, confirmado = false, motivo = '', mudo = false
    let reloj: ReturnType<typeof setTimeout> | undefined
    let proceso: { cortar(): void } | undefined
    const fin = (codigo: number | null) => {
      if (hecho) return
      hecho = true; clearTimeout(reloj); cortes.delete(cortar)
      if (confirmado && codigo === 0) apuntar(p.disco, 'correcto')
      else if (mudo) apuntar(p.disco, 'fallo', 'no responde')
      else if (cancelada || codigo === 2) apuntar(p.disco, 'cancelado')
      else apuntar(p.disco, 'fallo', motivo || (codigo === 0 ? 'el motor terminó sin confirmar que haya grabado' : `el motor terminó con código ${codigo}`))
      seguir()
    }
    // Un proceso atascado en un USB averiado puede no morir: pasada la espera, se da por terminado y se libera el hueco
    const cortar = () => { clearTimeout(reloj); reloj = setTimeout(() => fin(null), esperaCorteMs); proceso?.cortar() }
    const vigilar = () => { clearTimeout(reloj); reloj = setTimeout(() => { mudo = true; cortar() }, sinAvanceMs) }
    const linea = (l: string) => {
      if (hecho || mudo || cancelada) { if (l.trim() === '##USBOK##') confirmado = true; return }
      vigilar()
      const t = l.trim()
      const av = /^##USB##(limpiar|cuerpo|inicio|comprobar) (\d{1,3}\.\d)$/.exec(t)
      if (av) { if (Number(av[2]) <= 100) avisar({ disco: p.disco, estado: 'grabando', fase: av[1] as Fase, pct: Number(av[2]) }); return }
      if (t.startsWith('##USB##')) return
      if (t === '##USBOK##') { confirmado = true; return }
      const error = /^##USBERROR##(.+)$/.exec(t)
      if (error) motivo = error[1]
      avisar({ disco: p.disco, estado: 'grabando', linea: t.replace(/^##USB(ERROR|AVISO)##/, '') })
    }
    cortes.add(cortar)
    avisar({ disco: p.disco, estado: 'grabando' })
    vigilar()
    try { proceso = lanzar(p, linea, fin) } catch (e) { motivo = (e as Error).message; fin(null) }
  }

  for (const p of cola.slice(aLaVez)) avisar({ disco: p.disco, estado: 'espera' })
  seguir()
  return {
    cancelar() {
      if (cancelada || acabada) return
      cancelada = true
      for (const p of cola.splice(0)) apuntar(p.disco, 'cancelado')
      for (const cortar of [...cortes]) cortar()
      seguir()
    }
  }
}

export const fraseTanda = (n: number) => `BORRAR ${n} PENDRIVE${n === 1 ? '' : 'S'}`

/** Lo que llega de la pantalla para grabar: se valida entero antes de lanzar nada. */
export function validarGrabado(p: unknown): { imagen: string; discos: UsbPedido[]; comprobar: boolean } | null {
  const x = p as { imagen?: unknown; discos?: unknown; comprobar?: unknown; confirmo?: unknown } | null
  if (!x || typeof x.imagen !== 'string' || x.imagen.length > 260 || !/^[A-Za-z]:\\[^\r\n"\0]*\.(iso|img|bin)$/i.test(x.imagen)) return null
  if (!Array.isArray(x.discos) || !x.discos.length || x.discos.length > 128) return null
  const discos: UsbPedido[] = []
  for (const d of x.discos as Partial<UsbPedido>[]) {
    if (!d || !Number.isInteger(d.disco) || d.disco! < 0 || d.disco! > 127 || discos.some((o) => o.disco === d.disco)) return null
    if (typeof d.id !== 'string' || !/^[^\r\n\0]{1,200}$/.test(d.id) || !Number.isSafeInteger(d.bytes) || d.bytes! <= 0) return null
    if (typeof d.serie !== 'string' || !/^[^\r\n\0]{0,200}$/.test(d.serie)) return null
    discos.push({ disco: d.disco!, id: d.id, bytes: d.bytes!, serie: d.serie })
  }
  if (x.confirmo !== fraseTanda(discos.length)) return null
  return { imagen: x.imagen, discos, comprobar: x.comprobar !== false }
}

/** Para «Repetir los fallidos»: los números de disco cambian al reconectar, así que se busca por identificador, tamaño y
 *  serie. Si no hay exactamente un candidato, o hubo en la tanda otro pendrive igual, no se elige: se marca a mano. */
export function emparejar(fallidos: UsbPedido[], discos: { Numero: number; Id: string; Bytes: number; Serie: string; Motivo: string }[], otros: UsbPedido[] = []): { marcados: number[]; dudosos: number } {
  const iguales = (a: UsbPedido, b: UsbPedido) => a.id === b.id && a.bytes === b.bytes && a.serie === b.serie
  const marcados: number[] = []
  let dudosos = 0
  for (const f of fallidos) {
    const candidatos = discos.filter((d) => !d.Motivo && d.Id === f.id && d.Bytes === f.bytes && d.Serie === f.serie)
    if (candidatos.length === 1 && ![...fallidos, ...otros].some((o) => o !== f && iguales(o, f))) marcados.push(candidatos[0].Numero)
    else dudosos++
  }
  return { marcados, dudosos }
}

export const argumentosGrabar =(imagen: string, p: UsbPedido, comprobar: boolean) =>
  `-Accion Grabar -Imagen ${q(imagen)} -Disco ${p.disco} -DiscoId ${q(p.id)} -Bytes ${p.bytes} -Serie ${q(p.serie)}${comprobar ? ' -Comprobar' : ''} -Ejecutar -Confirmo ${q(`BORRAR DISCO ${p.disco}`)}`
