// Estado real de la base de ClamAV. La fecha del archivo no sirve (copiarlo la cambia) y «tiene pocos días» no es «está al día»:
// ClamAV publica base nueva a diario. La versión sale de la cabecera de cada base y se compara con la publicada.
import { closeSync, openSync, readSync } from 'node:fs'
import { join } from 'node:path'

export interface BaseLocal { fecha: string; dias: number; main: number; daily: number }
export interface Publicada { main: number; daily: number }
export type Vigencia = 'al-dia' | 'atrasada' | 'sin-comprobar'

// Cabecera de un .cvd o .cld: «ClamAV-VDB:21 Nov 2026 06-27 +0000:28190:…»
function leerCabecera(ruta: string): { ms: number; version: number } | null {
  let f: number | null = null
  try {
    f = openSync(ruta, 'r')
    const b = Buffer.alloc(512)
    const c = b.toString('latin1', 0, readSync(f, b, 0, 512, 0)).split(':')
    const ms = Date.parse((c[1] ?? '').replace(/(\d{2})-(\d{2})/, '$1:$2')), version = Number(c[2])
    return c[0] === 'ClamAV-VDB' && Number.isFinite(ms) && Number.isInteger(version) && version > 0 ? { ms, version } : null
  } catch { return null } finally { if (f !== null) closeSync(f) }
}

/** La base que hay en la carpeta; null si falta «daily» o «main» o no se reconocen. Tras actualizar pueden convivir .cvd y .cld. */
export function baseLocal(dir: string, ahora = Date.now()): BaseLocal | null {
  const mejor = (nombre: string) => ['cvd', 'cld'].map((e) => leerCabecera(join(dir, `${nombre}.${e}`))).filter((x) => x !== null).sort((a, b) => b.version - a.version)[0]
  const daily = mejor('daily'), main = mejor('main')
  if (!daily || !main) return null
  return { fecha: new Date(daily.ms).toLocaleDateString('es-ES', { day: '2-digit', month: '2-digit', year: 'numeric' }), dias: Math.max(0, Math.floor((ahora - daily.ms) / 86400000)), main: main.version, daily: daily.version }
}

/** Registro TXT de current.cvd.clamav.net (el que consulta freshclam): «programa:main:daily:…» */
export function publicada(txt: string): Publicada | null {
  const [, main, daily] = txt.split(':').map(Number)
  return Number.isInteger(main) && main > 0 && Number.isInteger(daily) && daily > 0 ? { main, daily } : null
}

export const vigencia = (local: Publicada, remota: Publicada | null): Vigencia =>
  !remota ? 'sin-comprobar' : local.daily >= remota.daily && local.main >= remota.main ? 'al-dia' : 'atrasada'
