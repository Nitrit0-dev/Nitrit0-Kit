import { contextBridge, ipcRenderer } from 'electron'
import type { EventoUsb, Resumen, UsbPedido } from '../main/tanda.ts'

export interface Disco { Numero: number; Nombre: string; GB: number; Estilo: string; Sistema: boolean; Kit: boolean; Serie: string; Id: string; Bus: string; USB: boolean; TieneWindows: boolean; Letras: string; Motivo: string }
export interface PlanClon { origen: number; destino: number; usado: number; carpeta: string; items: { tipo: 'ESP' | 'MSR' | 'Windows' | 'Recovery' | 'Datos'; bytes: number; letra: string; etiqueta: string; antes: number }[]; avisos: string[]; bloqueos: string[] }
export interface Peticion { extra?: 'Windows' | 'Datos'; soloSistema?: boolean;op: 'listar' | 'simular' | 'ejecutar' | 'limpiar'; origen?: number; destino?: number; origenId?: string; destinoId?: string; carpeta?: string; confirmo?: string }
export interface Fin { op: string; codigo: number | null; cancelado: boolean }

export interface DiscoUsb { Numero: number; Id: string; Nombre: string; Bytes: number; Bus: string; Serie: string; Letras: string; Etiquetas: string; Motivo: string; Grande: boolean }
export interface ImagenUsb { Ruta: string; Nombre: string; Bytes: number; Tipo: 'directa' | 'otra'; Motivo: string }
export type PeticionUsb = { accion: 'listar'; imagen?: string } | { accion: 'examinar'; imagen: string } | { accion: 'grabar'; imagen: string; discos: UsbPedido[]; comprobar: boolean; confirmo: string }

export type Operacion = 'enlinea' | 'inicializar' | 'crear' | 'formatear' | 'borrar' | 'letra' | 'activa' | 'ampliar' | 'encoger' | 'recuperacion' | 'comprobar'
export interface Particion { numero: number; offset: number; bytes: number; letra: string; etiqueta: string; sistema: string; libre: number | null; logica?: boolean; clase: 'arranque' | 'reservada' | 'recuperacion' | 'fabricante' | 'datos' | 'extendida' | 'dinamica' | 'otra'; activa: boolean; esWindows: boolean; esArranque: boolean; esKit: boolean; minimo: number | null; maximo: number | null }
export interface Hueco { offset: number; bytes: number; logico?: boolean }
export interface Salud { salud: string; temperatura: number | null; desgaste: number | null; errores: number | null }
export interface DiscoMapa { smart?: Salud | null;numero: number; id: string; nombre: string; bytes: number; estilo: string; bus: string; salud: string; sinConexion: boolean; soloLectura: boolean; esWindows: boolean; esKit: boolean; dinamico: boolean; particiones: Particion[]; huecos: Hueco[] }
export interface Mapa { t: 'mapa'; discos: DiscoMapa[]; letras: string[] }
export interface Plan { t: 'plan'; op: Operacion; pasos: string[]; avisos: string[]; bloqueos: string[]; frase: string; escribir: boolean }
export type EventoParticiones = Mapa | Plan | { t: 'error'; mensaje: string } | { t: 'fin'; ok: boolean; mensaje: string }
export interface PedidoParticion { op: Operacion; disco: number; discoId: string; offset: number; bytes: number; sistema: string; etiqueta: string; letra: string; estilo: string; tipo: string; forzar: boolean; sinHibernacion: boolean; sinPuntos: boolean }

const suscribir = <T,>(canal: string, cb: (v: T) => void) => { const f = (_e: unknown, v: T) => cb(v); ipcRenderer.on(canal, f); return () => { ipcRenderer.removeListener(canal, f) } }

const api = {
  donar: (): Promise<void> => ipcRenderer.invoke('donar'),
  estado: (): Promise<{ apoyo: boolean; tema: 'oscuro' | 'claro' | 'sistema'; hayScript: boolean; kit: boolean; hayParticiones: boolean; hayGrabador: boolean }> => ipcRenderer.invoke('estado'),
  correr: (p: Peticion): Promise<{ ok: boolean; mensaje: string }> => ipcRenderer.invoke('correr', p),
  cancelar: (): Promise<void> => ipcRenderer.invoke('cancelar'),
  particiones: (p: { accion: 'mapa' } | { accion: 'plan'; pedido: PedidoParticion } | { accion: 'aplicar'; pedido: PedidoParticion; confirmo: string }): Promise<{ ok: boolean; mensaje: string }> => ipcRenderer.invoke('particiones', p),
  alParticiones: (cb: (v: EventoParticiones) => void) => suscribir<EventoParticiones>('part:evento', cb),
  carpeta: (): Promise<string> => ipcRenderer.invoke('carpeta'),
  guardarRegistro: (lineas: string[]): Promise<string> => ipcRenderer.invoke('guardarRegistro', lineas),
  alLinea: (cb: (l: string) => void) => suscribir<string>('clon:linea', cb),
  alDiscos: (cb: (d: Disco[]) => void) => suscribir<Disco[]>('clon:discos', cb),
  alFase: (cb: (n: number) => void) => suscribir<number>('clon:fase', cb),
  alEspera: (cb: (t: string) => void) => suscribir<string>('clon:espera', cb),
  alPlan: (cb: (p: PlanClon) => void) => suscribir<PlanClon>('clon:plan', cb),
  alAvance: (cb: (pct: number) => void) => suscribir<number>('clon:avance', cb),
  alFin: (cb: (f: Fin) => void) => suscribir<Fin>('clon:fin', cb),
  grabar: (p: PeticionUsb): Promise<{ ok: boolean; mensaje: string }> => ipcRenderer.invoke('grabar', p),
  elegirImagen: (): Promise<string> => ipcRenderer.invoke('elegirImagen'),
  cancelarGrabado: (): Promise<void> => ipcRenderer.invoke('cancelarGrabado'),
  alUsbDiscos: (cb: (d: DiscoUsb[]) => void) => suscribir<DiscoUsb[]>('usb:discos', cb),
  alUsbImagen: (cb: (i: ImagenUsb) => void) => suscribir<ImagenUsb>('usb:imagen', cb),
  alUsbError: (cb: (t: string) => void) => suscribir<string>('usb:error', cb),
  alUsb: (cb: (e: EventoUsb) => void) => suscribir<EventoUsb>('usb:evento', cb),
  alUsbFin: (cb: (r: Resumen) => void) => suscribir<Resumen>('usb:fin', cb)
}
contextBridge.exposeInMainWorld('clonador', api)
export type ClonadorApi = typeof api
