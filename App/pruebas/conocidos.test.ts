import { test } from 'node:test'
import assert from 'node:assert/strict'
import { clasificar } from '../src/limpieza/renderer/conocidos.ts'

const etiqueta = (orden: string) => clasificar(orden).etiqueta

test('reconoce por el nombre del ejecutable, con o sin comillas', () => {
  assert.equal(etiqueta('"C:\\Program Files (x86)\\Steam\\steam.exe" -silent'), 'quitar')
  assert.equal(etiqueta('C:\\Program Files (x86)\\Steam\\steam.exe -silent'), 'quitar')
  assert.equal(etiqueta('"C:\\Users\\a\\AppData\\Local\\Microsoft\\OneDrive\\OneDrive.exe" /background'), 'opcional')
})

test('un lanzador Update.exe se mira por lo que arranca', () => {
  assert.equal(etiqueta('"C:\\Users\\a\\AppData\\Local\\Discord\\Update.exe" --processStart Discord.exe'), 'opcional')
  assert.equal(etiqueta('"C:\\Users\\a\\AppData\\Local\\Otro\\Update.exe"'), 'desconocido')
})

test('las apps de la Tienda se reconocen por su paquete', () => {
  assert.equal(etiqueta('tienda:MSTeams_8wekyb3d8bbwe'), 'opcional')
  assert.equal(etiqueta('tienda:SpotifyAB.SpotifyMusic_zpdnekdrzrea0'), 'quitar')
  assert.equal(etiqueta('tienda:Otro.MSTeams_abc'), 'desconocido')
})

test('lo de Windows y audio solo vale desde Windows o Archivos de programa', () => {
  assert.equal(etiqueta('%windir%\\system32\\SecurityHealthSystray.exe'), 'dejar')
  assert.equal(etiqueta('C:\\Windows\\System32\\DriverStore\\FileRepository\\x\\RtkAudUService64.exe -background'), 'dejar')
  assert.equal(etiqueta('"C:\\Program Files\\Synaptics\\SynTP\\SynTPEnh.exe"'), 'dejar')
  assert.equal(etiqueta('C:\\Users\\a\\AppData\\Roaming\\SecurityHealthSystray.exe'), 'desconocido')
  assert.equal(etiqueta('C:\\Windows\\..\\Users\\a\\SecurityHealthSystray.exe'), 'desconocido')
  assert.equal(etiqueta('C:\\Windows\\Temp\\SecurityHealthSystray.exe'), 'desconocido')
})

test('un parecido, un argumento o un acceso directo no heredan etiqueta', () => {
  assert.equal(etiqueta('C:\\x\\steam-helper.exe'), 'desconocido')
  assert.equal(etiqueta('C:\\x\\raro.exe "C:\\Windows\\System32\\SecurityHealthSystray.exe"'), 'desconocido')
  assert.equal(etiqueta('C:\\Windows\\System32\\cmd.exe /c C:\\x\\steam.exe'), 'desconocido')
  assert.equal(etiqueta('C:\\Users\\a\\AppData\\Roaming\\Microsoft\\Windows\\Start Menu\\Programs\\Startup\\Spotify.lnk'), 'desconocido')
  assert.equal(etiqueta(''), 'desconocido')
  assert.equal(etiqueta('constructor.exe'), 'desconocido')
})
