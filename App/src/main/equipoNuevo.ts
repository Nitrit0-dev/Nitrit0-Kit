// «Equipo nuevo»: qué pasos se han hecho en cada equipo. Se guarda en Ajustes.json, que puede venir estropeado o editado a mano.
export const PASOS = ['Actualizar_Windows.ps1', 'Reparar_Drivers_OEM.ps1', 'Instalador_Basico.ps1', 'Actualizar_Software.ps1', 'Desinstalar_Bloatware_Win11.ps1', 'Activar_Seguridad_Windows.ps1', 'Informe_Entrega.ps1'] as const
export type EstadoMarca = 'hecho' | 'saltado'
export type Marcas = Record<string, { estado: EstadoMarca; fecha: number }>
export type Todo = Record<string, Marcas>

const objeto = (v: unknown): Record<string, unknown> => (v && typeof v === 'object' && !Array.isArray(v) ? (v as Record<string, unknown>) : {})
const clave = (equipo: string) => equipo.toUpperCase()

export function marcasDe(todo: unknown, equipo: string): Marcas {
  const t = objeto(todo), k = clave(equipo)
  const suyas = objeto(Object.hasOwn(t, k) ? t[k] : null)
  const r: Marcas = {}
  for (const paso of PASOS) {
    const m = objeto(suyas[paso])
    if ((m.estado === 'hecho' || m.estado === 'saltado') && typeof m.fecha === 'number') r[paso] = { estado: m.estado, fecha: m.fecha }
  }
  return r
}

/** Devuelve lo guardado con la marca puesta o quitada (estado null). paso null: borra todo lo de ese equipo. */
export function marcar(todo: unknown, equipo: string, paso: string | null, estado: EstadoMarca | null, ahora: number): Todo {
  const t = { ...objeto(todo) } as Todo
  if (paso !== null && !(PASOS as readonly string[]).includes(paso)) return t
  const suyas = paso === null ? {} : marcasDe(t, equipo)
  if (paso !== null) { if (estado) suyas[paso] = { estado, fecha: ahora }; else delete suyas[paso] }
  t[clave(equipo)] = suyas
  return t
}
