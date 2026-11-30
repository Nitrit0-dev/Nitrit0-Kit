import type { MenuItemConstructorOptions } from 'electron'

/** Scripts que se pueden pedir desde el menú de la bandeja (id del catálogo). Los lanza la interfaz, con sus confirmaciones. */
export const SCRIPTS_BANDEJA = { internet: 'Monitor_Latencia_y_Red.ps1', auditoria: 'Auditoria_Seguridad.ps1', duplicados: 'Buscar_Duplicados.ps1', espacio: 'Analizar_Espacio_Disco.ps1' } as const
/** Programas de terceros de «Técnico»: solo salen si están en este equipo (la copia instalada no lleva Apps\). */
export const HERRAMIENTAS_BANDEJA = ['Process Explorer', 'Autoruns', 'WizTree']

export interface DatosBandeja {
  tecnico: boolean
  perfiles: { id: string; texto: string; activo: boolean }[]
  memoriaAuto: boolean
  antivirus: boolean
  herramientas: string[]
}
export interface AccionesBandeja {
  abrir: () => void
  perfil: (id: string) => void
  /** «diagnostico» o el id de un script */
  pedir: (accion: string) => void
  limpiar: () => void
  liberar: () => void
  memoriaAuto: (on: boolean) => void
  antivirus: () => void
  informes: () => void
  herramienta: (id: string) => void
  salir: () => void
}

export function plantillaBandeja(d: DatosBandeja, a: AccionesBandeja): MenuItemConstructorOptions[] {
  const raya: MenuItemConstructorOptions = { type: 'separator' }
  const tecnico: MenuItemConstructorOptions[] = [
    { label: 'Auditoría de seguridad', click: () => a.pedir(SCRIPTS_BANDEJA.auditoria) },
    { label: 'Buscar duplicados (solo lectura)', click: () => a.pedir(SCRIPTS_BANDEJA.duplicados) },
    { label: 'Espacio y descargas antiguas', click: () => a.pedir(SCRIPTS_BANDEJA.espacio) },
    { label: 'Abrir carpeta de informes', click: a.informes },
    ...(d.herramientas.length ? [raya, ...d.herramientas.map((id) => ({ label: id, click: () => a.herramienta(id) }))] : [])
  ]
  return [
    { label: 'Abrir Nitrit0 Total Repair', click: a.abrir },
    raya,
    { label: 'Perfil de uso', submenu: d.perfiles.map((p) => ({ label: p.texto, type: 'radio' as const, checked: p.activo, click: () => a.perfil(p.id) })) },
    raya,
    { label: 'Diagnóstico rápido (solo lectura)', click: () => a.pedir('diagnostico') },
    { label: 'Comprobar internet', click: () => a.pedir(SCRIPTS_BANDEJA.internet) },
    { label: 'Limpiar temporales…', click: a.limpiar },
    { label: 'Memoria', submenu: [
      { label: 'Liberar memoria ahora', click: a.liberar },
      { label: 'Liberar sola si la RAM pasa del 90 %', type: 'checkbox', checked: d.memoriaAuto, click: (i) => a.memoriaAuto(i.checked) }
    ] },
    ...(d.antivirus ? [{ label: 'Revisar archivos (Verdict)', click: a.antivirus }] : []),
    ...(d.tecnico ? [raya, { label: 'Técnico', submenu: tecnico }] : []),
    raya,
    { label: 'Salir', click: a.salir }
  ]
}
