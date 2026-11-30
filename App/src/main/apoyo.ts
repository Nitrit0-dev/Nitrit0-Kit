// Botón de apoyo, común a las cuatro apps. La dirección es fija y vive en el proceso principal: la interfaz no puede pedir otra.
import { spawn } from 'node:child_process'
import { readFileSync } from 'node:fs'
import { join } from 'node:path'

export const URL_APOYO = 'https://paypal.me/Nitritog'

/** Manda «MostrarApoyo» de Datos\Ajustes.json. En un kit de antes, sin ese ajuste, se enseña solo en el público (OcultarPeligro). Sin ajustes legibles, no se enseña. */
export function mostrarApoyo(datos: string): boolean {
  try {
    const a = JSON.parse(readFileSync(join(datos, 'Ajustes.json'), 'utf8').replace(/^﻿/, '')) as { MostrarApoyo?: unknown; OcultarPeligro?: unknown }
    return typeof a.MostrarApoyo === 'boolean' ? a.MostrarApoyo : a.OcultarPeligro === true
  } catch { return false }
}

/** Abre el navegador por el Explorador: así no hereda los permisos de administrador de la app. */
export function abrirApoyo() {
  const h = spawn(join(process.env.SystemRoot ?? 'C:\\Windows', 'explorer.exe'), [URL_APOYO], { detached: true, stdio: 'ignore' })
  h.on('error', () => { /* sin Explorador no hay nada que hacer */ })
  h.unref()
}
