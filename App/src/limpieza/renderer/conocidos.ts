// Programas habituales del arranque: qué son, en una frase, y si conviene dejarlos. Solo es presentación: no cambia nada del equipo.
// Para ampliar la lista, añade el nombre exacto del ejecutable en minúsculas.
export type Etiqueta = 'quitar' | 'opcional' | 'desconocido' | 'dejar'
export interface Consejo { etiqueta: Etiqueta; explica: string }

const DESCONOCIDO: Consejo = { etiqueta: 'desconocido', explica: 'No está en nuestra lista. Si dudas, déjalo como está.' }
const lista = new Map<string, Consejo>()
const añadir = (etiqueta: Etiqueta, explica: string, ...ejecutables: string[]) => { for (const e of ejecutables) lista.set(e, { etiqueta, explica }) }

// Se pueden desactivar: el programa sigue funcionando cuando lo abres tú
añadir('quitar', 'Tienda de juegos Steam. Ábrela cuando vayas a jugar.', 'steam.exe')
añadir('quitar', 'Tienda de juegos de Epic. Ábrela cuando vayas a jugar.', 'epicgameslauncher.exe')
añadir('quitar', 'Tienda de juegos GOG Galaxy. Ábrela cuando vayas a jugar.', 'galaxyclient.exe')
añadir('quitar', 'Aplicación de juegos de EA. Ábrela cuando vayas a jugar.', 'eadesktop.exe', 'ealauncher.exe')
añadir('quitar', 'Ubisoft Connect. Ábrelo cuando vayas a jugar.', 'upc.exe', 'ubisoftconnect.exe')
añadir('quitar', 'Battle.net. Ábrelo cuando vayas a jugar.', 'battle.net.exe')
añadir('quitar', 'Cliente de Riot Games. Se abre al lanzar el juego.', 'riotclientservices.exe')
añadir('quitar', 'Overwolf, añadidos para juegos. Ábrelo cuando lo necesites.', 'overwolf.exe', 'overwolflauncher.exe')
añadir('quitar', 'Spotify. No hace falta que arranque solo.', 'spotify.exe')
añadir('quitar', 'Zoom. Se abre al entrar en una reunión.', 'zoom.exe')
añadir('quitar', 'Skype. Ábrelo cuando vayas a usarlo.', 'skype.exe')
añadir('quitar', 'Ayudante de iTunes. iTunes funciona igual sin él.', 'ituneshelper.exe')
añadir('quitar', 'Descargas por torrent. Ábrelo cuando vayas a descargar.', 'utorrent.exe', 'qbittorrent.exe', 'bittorrent.exe')
añadir('quitar', 'Navegador que se precarga para abrir antes. Funciona igual sin esto.', 'chrome.exe', 'msedge.exe', 'brave.exe', 'opera.exe')
añadir('quitar', 'CCleaner. No hace falta que esté siempre abierto.', 'ccleaner.exe', 'ccleaner64.exe')

// Opcionales: depende de cómo se use el equipo
añadir('opcional', 'Déjalo si guardas ahí tus copias o tus documentos.', 'onedrive.exe', 'googledrivefs.exe', 'dropbox.exe', 'iclouddrive.exe', 'icloudservices.exe', 'megasync.exe', 'terabox.exe')
añadir('opcional', 'Chat. Déjalo si quieres recibir los mensajes nada más encender.', 'discord.exe', 'teams.exe', 'ms-teams.exe', 'slack.exe', 'telegram.exe', 'whatsapp.exe')
añadir('opcional', 'Software de Logitech. Sin él pueden fallar botones extra o luces.', 'lghub.exe', 'lghub_system_tray.exe', 'logioptions.exe', 'logioptionsplus_appbroker.exe')
añadir('opcional', 'Software de Razer. Sin él pueden fallar botones extra o luces.', 'razerappengine.exe', 'rzsynapse.exe')
añadir('opcional', 'Software de Corsair. Sin él pueden fallar botones, luces o ventiladores.', 'icue.exe')
añadir('opcional', 'Software de SteelSeries. Sin él pueden fallar botones extra o luces.', 'steelseriesgg.exe')
añadir('opcional', 'MSI Afterburner. Déjalo si controla los ventiladores o el rendimiento de la gráfica.', 'msiafterburner.exe')
añadir('opcional', 'Cambiador de voz. Déjalo solo si lo usas a diario.', 'voicemod.exe', 'voicemoddesktop.exe')
añadir('opcional', 'Fondos de pantalla animados. Sin él vuelve el fondo fijo.', 'wallpaper32.exe', 'wallpaper64.exe')
añadir('opcional', 'Control a distancia del equipo. Si nadie lo usa, desactívalo.', 'anydesk.exe', 'teamviewer.exe')
añadir('opcional', 'Adobe: busca actualizaciones y sincroniza archivos.', 'adobearm.exe', 'creative cloud.exe', 'ccxprocess.exe')
añadir('opcional', 'Busca actualizaciones de Java.', 'jusched.exe')

// Mejor dejarlos. Solo cuentan si están en Windows o en Archivos de programa
const protegidos = new Set<string>()
const dejar = (explica: string, ...ejecutables: string[]) => { añadir('dejar', explica, ...ejecutables); for (const e of ejecutables) protegidos.add(e) }
dejar('Icono de Seguridad de Windows.', 'securityhealthsystray.exe')
dejar('Teclado e idioma de Windows.', 'ctfmon.exe')
dejar('Audio Realtek. Sin él puede dejar de sonar bien.', 'rtkauduservice.exe', 'rtkauduservice64.exe', 'rtkngui64.exe', 'ravbg64.exe', 'ravcpl64.exe')
dejar('Efectos de audio Waves. Sin él puede cambiar el sonido.', 'wavessvc64.exe')
dejar('Panel táctil. Sin él pueden fallar los gestos.', 'syntpenh.exe', 'etdctrl.exe')
dejar('Icono de tu antivirus. Déjalo activo.', 'egui.exe', 'avastui.exe', 'avgui.exe', 'avpui.exe', 'bdagent.exe')

// Apps de la Tienda: se reconocen por el nombre de familia del paquete (lo que va antes del guion bajo)
const tienda = new Map<string, Consejo>([
  ['msteams', { etiqueta: 'opcional', explica: 'Teams. Déjalo si quieres recibir los mensajes nada más encender.' }],
  ['spotifyab.spotifymusic', { etiqueta: 'quitar', explica: 'Spotify. No hace falta que arranque solo.' }],
  ['microsoft.windowsterminal', { etiqueta: 'quitar', explica: 'Terminal de Windows. Se abre igual cuando la necesites.' }],
  ['microsoft.yourphone', { etiqueta: 'opcional', explica: 'Enlace móvil. Déjalo si ves el teléfono en el PC.' }],
  ['microsoft.startexperiencesapp', { etiqueta: 'quitar', explica: 'Noticias y sugerencias de Windows. No hace falta.' }],
  ['microsoft.commandpalette', { etiqueta: 'opcional', explica: 'Paleta de comandos de PowerToys. Déjala si usas su atajo.' }],
  ['claude', { etiqueta: 'opcional', explica: 'Asistente Claude. Se puede abrir cuando lo necesites.' }]
])
const DE_SISTEMA = /^(?:[a-z]:\\(?:windows|program files(?: \(x86\))?)|%(?:windir|systemroot|programfiles|programfiles\(x86\))%)\\/
/** Dónde está y cómo se llama lo que se ejecuta, a partir de la orden de arranque. */
function ejecutable(orden: string): { exe: string; ruta: string } {
  const o = orden.trim().replace(/\//g, '\\')
  const ruta = (o.startsWith('"') ? o.slice(1, o.indexOf('"', 1)) : /^.*?\.(?:exe|lnk|bat|cmd|vbs|scr)(?=\s|,|$)/i.exec(o)?.[0] ?? '').toLowerCase()
  let exe = ruta.split('\\').pop() ?? ''
  // Discord, Slack y otros arrancan con un Update.exe que recibe el programa real
  if (exe === 'update.exe') exe = /\s--processstart(?:andwait)?[ =]"?([\w .-]+?\.exe)/i.exec(orden)?.[1]?.toLowerCase() ?? exe
  return { exe, ruta }
}

export function clasificar(orden: string): Consejo {
  if (orden.startsWith('tienda:')) return tienda.get(orden.slice(7).split('_')[0].toLowerCase()) ?? DESCONOCIDO
  const { exe, ruta } = ejecutable(orden)
  const c = lista.get(exe)
  if (!c) return DESCONOCIDO
  // Un programa que se pone el nombre de uno de Windows desde la carpeta del usuario no hereda el «Mejor dejarlo»
  if (protegidos.has(exe) && (!DE_SISTEMA.test(ruta) || ruta.includes('\\..\\') || ruta.includes('\\temp\\'))) return DESCONOCIDO
  return c
}
