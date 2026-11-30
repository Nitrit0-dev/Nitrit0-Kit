// Un solo motor de Electron para todas las apps del pack (antes cada una llevaba sus propios ~360 MB). El lanzador de cada una pasa --nit-app=<nombre>.
// Solo se admiten estos nombres: la ruta nunca sale de los argumentos. Antivirus y clonador viajan en un .asar aparte, solo en el pack personal.
const { app, dialog } = require('electron')
const { existsSync } = require('node:fs')
const { join } = require('node:path')

const nombre = (process.argv.find((a) => a.startsWith('--nit-app=')) ?? '').slice('--nit-app='.length)
const aparte = (n) => join(process.resourcesPath, `${n}.asar`, `out-${n}`, 'main', 'index.js')
const entradas = { limpieza: join(__dirname, 'out-limpieza', 'main', 'index.js'), antivirus: aparte('antivirus'), clonador: aparte('clonador') }

if (!nombre) require('./out/main/index.js')
else if (Object.hasOwn(entradas, nombre) && existsSync(entradas[nombre])) {
  app.setAppUserModelId(`es.nitrit0.${nombre}`)   // cada app con su propio grupo en la barra de tareas
  require(entradas[nombre])
} else app.whenReady().then(() => { dialog.showErrorBox('Nitrit0', 'Este pack no lleva esa aplicación.'); app.quit() })
