import { readdirSync, statSync } from 'node:fs'

export interface Habitual { nombre: string; ruta: string; vacia: boolean }

/** De las carpetas candidatas, las que existen. «vacia» evita gastar un análisis en una carpeta sin nada (el desktop.ini de Windows no cuenta). */
export function carpetasHabituales(candidatas: { nombre: string; ruta: string }[]): Habitual[] {
  return candidatas.flatMap((c) => {
    try { if (!statSync(c.ruta).isDirectory()) return [] } catch (e) { if ((e as NodeJS.ErrnoException).code === 'ENOENT') return [] }
    let vacia = false
    try { vacia = readdirSync(c.ruta).every((n) => n.toLowerCase() === 'desktop.ini') } catch { /* sin permiso para listarla: se intenta revisar y el análisis dirá por qué no puede */ }
    return [{ ...c, vacia }]
  })
}
