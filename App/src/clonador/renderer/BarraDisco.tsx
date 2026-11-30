import type { DiscoMapa, Hueco, Particion } from '../preload'

const num = (n: number, d = 1) => n.toLocaleString('es-ES', { maximumFractionDigits: d })
export const tam = (b: number) => (b >= 1024 ** 3 ? `${num(b / 1024 ** 3)} GB` : `${num(b / 1024 ** 2, 0)} MB`)
export const CLASE: Record<Particion['clase'], string> = { arranque: 'Arranque (EFI)', reservada: 'Reservada de Windows', recuperacion: 'Recuperación', fabricante: 'Del fabricante', datos: 'Datos', extendida: 'Extendida', dinamica: 'Dinámica', otra: 'Otro tipo' }
export const nombreParticion = (p: Particion) => (p.letra ? `${p.letra}: ${p.etiqueta}`.trim() : p.esWindows ? 'Windows' : CLASE[p.clase])
const CORTO: Partial<Record<Particion['clase'], string>> = { arranque: 'EFI', reservada: 'MSR', recuperacion: 'Recup.', fabricante: 'Fabr.', extendida: 'Ext.' }

export type Eleccion = { disco: number; offset: number; hueco: boolean }

const SALUD: Record<string, string> = { Healthy: 'correcta', Warning: 'con avisos', Unhealthy: 'mala' }

/** Salud física del disco según Windows. Solo lo que el disco da; los umbrales de aviso son los del clonador (desgaste ≥ 85, errores > 0). */
export function SaludDisco({ disco }: { disco: DiscoMapa }) {
  const s = disco.smart
  if (!s) return null
  const datos: [string, boolean][] = []
  if (SALUD[s.salud]) datos.push([`Salud: ${SALUD[s.salud]}`, s.salud !== 'Healthy'])
  if (s.temperatura !== null) datos.push([`${s.temperatura} °C`, false])
  if (s.desgaste) datos.push([`Desgaste: ${s.desgaste} %`, s.desgaste >= 85])
  if (s.errores) datos.push([`Errores de lectura sin corregir: ${s.errores}`, true])
  return datos.length ? <ul className="etiquetas" aria-label={`Salud del disco ${disco.numero}`}>{datos.map(([t, mal]) => <li key={t} className={mal ? 'mal' : undefined}>{mal ? '⚠ ' : ''}{t}</li>)}</ul> : null
}

/** Mapa de un disco: una barra con sus particiones y huecos. Con «alElegir» cada trozo es un botón; sin él, solo se mira. */
export default function BarraDisco({ disco: x, elegido, ocupado, alElegir }: { disco: DiscoMapa; elegido?: Eleccion | null; ocupado?: boolean; alElegir?: (e: Eleccion) => void }) {
  const entero = x.estilo === 'RAW' || x.sinConexion || (!x.particiones.length && !x.huecos.length)
  const trozos = [...x.particiones.filter((t) => t.clase !== 'extendida').map((t) => ({ t: t as Particion | null, h: null as Hueco | null, offset: t.offset, bytes: t.bytes })), ...x.huecos.map((t) => ({ t: null as Particion | null, h: t as Hueco | null, offset: t.offset, bytes: t.bytes }))]
    .sort((a, b) => a.offset - b.offset)
  const pinta = (clave: number, clase: string, ancho: number, titulo: string, pulsado: boolean, e: Eleccion, dentro: React.ReactNode) => alElegir
    ? <button key={clave} className={`trozo ${clase}`} style={{ flexGrow: ancho }} aria-pressed={pulsado} disabled={ocupado} title={titulo} onClick={() => alElegir(e)}>{dentro}</button>
    : <li key={clave} className={`trozo ${clase}`} style={{ flexGrow: ancho }} title={titulo}>{dentro}</li>
  const contenido = entero
    ? pinta(-1, 'libre', 1, x.sinConexion ? 'Sin conexión' : 'Sin inicializar', elegido?.disco === x.numero, { disco: x.numero, offset: -1, hueco: false }, <><b>{x.sinConexion ? 'Sin conexión' : 'Sin inicializar'}</b><span>{tam(x.bytes)}</span></>)
    : trozos.map((s) => pinta(s.offset, `${s.t ? s.t.clase : 'libre'}${s.t?.esWindows ? ' windows' : ''}`, Math.max(Math.sqrt(s.bytes / x.bytes), 0.06),
      s.t ? `${nombreParticion(s.t)}${s.t.logica ? ' (unidad lógica)' : ''} · ${tam(s.bytes)}` : `${s.h?.logico ? 'Libre dentro de la extendida' : 'Sin asignar'} · ${tam(s.bytes)}`,
      elegido?.disco === x.numero && elegido.offset === s.offset, { disco: x.numero, offset: s.offset, hueco: !s.t },
      <>
        <b>{s.t ? (!s.t.letra && !s.t.esWindows && CORTO[s.t.clase]) || nombreParticion(s.t) : s.h?.logico ? 'Libre en extendida' : 'Sin asignar'}</b><span>{tam(s.bytes)}{s.t?.esKit ? ' · kit' : ''}</span>
        {s.t && s.t.libre !== null && <i style={{ width: `${Math.round(100 - (s.t.libre / s.t.bytes) * 100)}%` }} aria-hidden="true" />}
      </>))
  return alElegir ? <div className="barra-disco">{contenido}</div> : <ul className="barra-disco fija" aria-label={`Particiones del disco ${x.numero}`}>{contenido}</ul>
}
