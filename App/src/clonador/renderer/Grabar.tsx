import { useEffect, useRef, useState } from 'react'
import { Medidor, PageHeader, Veredicto } from '../../renderer/src/componentes/Basicos'
import type { DiscoUsb, Fin, ImagenUsb } from '../preload'
import { emparejar, fraseTanda, type EventoUsb, type Fase, type Resumen, type UsbPedido } from '../main/tanda'
import { tam } from './BarraDisco'

const limpiar = (e: unknown) => String(e).replace(/^Error: (Error invoking remote method '[^']+': )?(Error: )?/, '')
const FASE: Record<Fase, string> = { limpiar: 'Preparando', cuerpo: 'Copiando', inicio: 'Cerrando', comprobar: 'Comprobando' }
const cabe = (d: DiscoUsb, i: ImagenUsb | null) => !i || (Math.ceil(i.Bytes / 4096) * 4096 <= d.Bytes && d.Bytes >= 2 * 1024 ** 2)
const motivo = (d: DiscoUsb, i: ImagenUsb | null) => d.Motivo || (cabe(d, i) ? '' : 'no cabe la imagen')
// Pendrives que no se distinguen entre sí: si cambian de puerto, uno hereda el número del otro y el motor no lo nota
function gemelos(discos: DiscoUsb[]): number[][] {
  const grupos = new Map<string, number[]>()
  for (const d of discos) { const k = JSON.stringify([d.Nombre, d.Bytes, d.Serie]); grupos.set(k, [...(grupos.get(k) ?? []), d.Numero]) }
  return [...grupos.values()].filter((g) => g.length > 1)
}
const avisoGemelos = (g: number[][]) => `Hay pendrives iguales (mismo nombre, tamaño y serie): ${g.map((n) => `discos ${n.slice(0, -1).join(', ')} y ${n.at(-1)}`).join('; ')}. Si cambias alguno de puerto, vuelve a leer antes de grabar.`
const queEs = (d: DiscoUsb) => [`Disco ${d.Numero}`, tam(d.Bytes), d.Bus, d.Letras && `${d.Letras.split(' ').map((l) => `${l}:`).join(' ')} ${d.Etiquetas}`.trim(), d.Serie && `serie …${d.Serie.slice(-8)}`].filter(Boolean).join(' · ')

// Lo que se enseña de cada pendrive mientras se graba. «desde» sirve para calcular la velocidad de la fase en curso.
interface Fila { disco: DiscoUsb; estado: EventoUsb['estado']; fase?: Fase; pct: number; velocidad: number; motivo?: string; lineas: string[]; desde?: { t: number; bytes: number } }
const total = (f: Fila, comprobar: boolean) => {
  if (f.estado === 'correcto') return 100
  if (!f.fase || f.fase === 'limpiar') return 0
  if (!comprobar) return f.fase === 'cuerpo' ? f.pct * 0.99 : 99
  return f.fase === 'cuerpo' ? f.pct / 2 : f.fase === 'inicio' ? 50 : 50 + f.pct / 2
}
function avanzar(f: Fila, e: EventoUsb, bytes: number): Fila {
  const x: Fila = { ...f, estado: e.estado, motivo: e.motivo ?? f.motivo }
  if (e.linea) x.lineas = [...f.lineas, e.linea].slice(-200)
  if (!e.fase || e.pct === undefined) return x
  const ahora = Date.now(), hecho = (e.pct / 100) * bytes
  if (e.fase !== f.fase || !f.desde) { x.desde = { t: ahora, bytes: hecho }; x.velocidad = 0 }
  else if (ahora - f.desde.t > 1000) x.velocidad = (hecho - f.desde.bytes) / ((ahora - f.desde.t) / 1000)
  x.fase = e.fase; x.pct = e.pct
  return x
}
const textoEstado = (f: Fila) => f.estado === 'espera' ? 'En espera' : f.estado === 'correcto' ? 'Correcto' : f.estado === 'cancelado' ? 'Cancelado: hay que volver a grabarlo'
  : f.estado === 'fallo' ? `Falló: ${f.motivo ?? 'sin motivo'}` : f.fase ? `${FASE[f.fase]}${f.fase === 'cuerpo' || f.fase === 'comprobar' ? ` ${Math.floor(f.pct)} %` : ''}` : 'Preparando'

export default function Grabar({ visible, alOcupar, ocupadoFuera }: { visible: boolean; alOcupar: (si: boolean) => void; ocupadoFuera: boolean }) {
  const [imagen, setImagen] = useState<ImagenUsb | null>(null)
  const [discos, setDiscos] = useState<DiscoUsb[] | null>(null)
  const [marcados, setMarcados] = useState<number[]>([])
  const [comprobar, setComprobar] = useState(true)
  const [trabajo, setTrabajo] = useState<'' | 'listar' | 'examinar' | 'grabar'>('')
  const [filas, setFilas] = useState<Fila[] | null>(null)   // no nulo = se está grabando o se enseña el resultado
  const [resumen, setResumen] = useState<Resumen | null>(null)
  const [error, setError] = useState('')
  const [aviso, setAviso] = useState('')
  const [pidiendo, setPidiendo] = useState(false)
  const [cortando, setCortando] = useState(false)
  const [frase, setFrase] = useState('')
  const trabajoRef = useRef('')
  const imagenRef = useRef<ImagenUsb | null>(null)
  const enTanda = useRef<UsbPedido[]>([])
  const llego = useRef(false)   // si la lista o la imagen pedidas han llegado: un motor que revienta puede acabar sin decir nada
  const repetir = useRef<{ fallidos: UsbPedido[]; otros: UsbPedido[] } | null>(null)
  const dialogo = useRef<HTMLDialogElement>(null)
  const dialogoCortar = useRef<HTMLDialogElement>(null)
  const poner = (t: typeof trabajo) => { trabajoRef.current = t; setTrabajo(t); alOcupar(t !== '') }
  const ponImagen = (i: ImagenUsb | null) => { imagenRef.current = i; setImagen(i) }

  const pedir = async (p: Parameters<typeof window.clonador.grabar>[0]) => {
    const fallo = (t: string) => { poner(''); setError(t); if (p.accion === 'listar') setDiscos((x) => x ?? []); if (p.accion === 'grabar') setFilas(null) }
    try { const r = await window.clonador.grabar(p); if (!r.ok) fallo(r.mensaje) } catch (e) { fallo(limpiar(e)) }
  }
  // Releer siempre borra las marcas: los números de disco pueden haber cambiado
  const listar = () => { llego.current = false; repetir.current = null; setMarcados([]); setDiscos(null); setFilas(null); setResumen(null); poner('listar'); void pedir({ accion: 'listar', imagen: imagenRef.current?.Ruta }) }

  useEffect(() => {
    const quitar = [
      window.clonador.alUsbDiscos((d) => {
        llego.current = true
        setDiscos(d)
        const r = repetir.current
        if (!r) return
        repetir.current = null
        const e = emparejar(r.fallidos, d.filter((x) => !motivo(x, imagenRef.current) ).map((x) => ({ ...x, Motivo: '' })), r.otros)
        setMarcados(e.marcados)
        // No se abre solo el diálogo de borrado: primero se ve la lista recién leída con las marcas
        if (e.dudosos) setAviso(e.dudosos === 1 ? 'Hay un pendrive que no puedo reconocer con seguridad: revisa las marcas y márcalo a mano.' : `Hay ${e.dudosos} pendrives que no puedo reconocer con seguridad: revisa las marcas y márcalos a mano.`)
        else setAviso(e.marcados.length === 1 ? 'Se ha marcado el pendrive que falló: revísalo y pulsa «Grabar».' : `Se han marcado los ${e.marcados.length} pendrives que fallaron: revísalos y pulsa «Grabar».`)
      }),
      window.clonador.alUsbImagen((i) => { llego.current = true; ponImagen(i) }),
      window.clonador.alUsbError((t) => setError(t)),
      window.clonador.alUsb((e) => setFilas((a) => a?.map((f) => (f.disco.Numero === e.disco ? avanzar(f, e, imagenRef.current?.Bytes ?? 0) : f)) ?? a)),
      window.clonador.alUsbFin((r) => { setResumen(r); setCortando(false); poner('') }),
      window.clonador.alFin((f: Fin) => {
        const sinNada = (que: string) => { if (!llego.current) setError((x) => x || `${que} Vuelve a intentarlo y, si sigue igual, revisa el kit.`) }
        if (f.op === 'usb-examinar' && trabajoRef.current === 'examinar') { sinNada('No se ha podido examinar la imagen.'); if (imagenRef.current) listar(); else poner('') }   // releer bloquea el disco donde esté la imagen
        if (f.op === 'usb-listar' && trabajoRef.current === 'listar') { sinNada('No se han podido leer los discos.'); setDiscos((x) => x ?? []); repetir.current = null; poner('') }
      })
    ]
    return () => quitar.forEach((q) => q())
  }, [])
  // La lista se lee la primera vez que se abre la pestaña (solo cabe una operación a la vez en toda la app)
  useEffect(() => { if (visible && !discos && !trabajoRef.current && !ocupadoFuera) listar() }, [visible, ocupadoFuera])
  useEffect(() => { const el = dialogo.current; if (!el) return; if (pidiendo && !el.open) el.showModal(); if (!pidiendo && el.open) el.close() }, [pidiendo])
  useEffect(() => { const el = dialogoCortar.current; if (!el) return; if (cortando && !el.open) el.showModal(); if (!cortando && el.open) el.close() }, [cortando])

  const elegirImagen = async () => {
    try {
      const ruta = await window.clonador.elegirImagen()
      if (!ruta) return
      setError(''); setAviso(''); ponImagen(null); setMarcados([]); setFilas(null); setResumen(null); llego.current = false; poner('examinar')
      void pedir({ accion: 'examinar', imagen: ruta })
    } catch (e) { setError(limpiar(e)) }
  }
  const lista = [...(discos ?? [])].sort((a, b) => Number(!!motivo(a, imagen)) - Number(!!motivo(b, imagen)) || a.Numero - b.Numero)
  const elegidos = lista.filter((d) => marcados.includes(d.Numero) && !motivo(d, imagen))
  const n = elegidos.length, cuantos = `${n} pendrive${n === 1 ? '' : 's'}`
  const libre = !trabajo && !ocupadoFuera
  const iguales = gemelos(lista.filter((d) => !motivo(d, imagen)))
  const igualesElegidos = iguales.filter((g) => elegidos.some((d) => g.includes(d.Numero)))
  const listo = libre && imagen?.Tipo === 'directa' && n > 0

  const grabar = () => {
    if (!imagen) return
    const discosPedidos: UsbPedido[] = elegidos.map((d) => ({ disco: d.Numero, id: d.Id, bytes: d.Bytes, serie: d.Serie }))
    enTanda.current = discosPedidos
    setPidiendo(false); setError(''); setAviso(''); setResumen(null)
    setFilas(elegidos.map((d) => ({ disco: d, estado: 'espera', pct: 0, velocidad: 0, lineas: [] })))
    poner('grabar')
    void pedir({ accion: 'grabar', imagen: imagen.Ruta, discos: discosPedidos, comprobar, confirmo: frase })
  }
  const repetirFallidos = () => {
    const mal = new Set(filas?.filter((f) => f.estado === 'fallo').map((f) => f.disco.Numero))
    const fallidos = enTanda.current.filter((p) => mal.has(p.disco)), otros = enTanda.current.filter((p) => !mal.has(p.disco))
    setError(''); setAviso('')
    listar()
    repetir.current = { fallidos, otros }
  }
  const hechos = resumen ? [`${resumen.correctos} correcto${resumen.correctos === 1 ? '' : 's'}`, resumen.fallidos && `${resumen.fallidos} con fallo`, resumen.cancelados && `${resumen.cancelados} cancelado${resumen.cancelados === 1 ? '' : 's'}`].filter(Boolean).join(', ') : ''

  return (
    <div className="pagina clonar grabar" hidden={!visible}>
      <PageHeader titulo="Grabar USB" subtitulo="Graba una imagen de Linux o de rescate en varios pendrives a la vez. Cada pendrive se borra entero." />
      {error && <Veredicto tono="error" titulo="No se pudo">{error}</Veredicto>}
      {aviso && <p className="aviso-txt" role="alert">{aviso}</p>}

      {!filas && <>
        <div className="grabar-columnas">
          <section className="bloque" aria-label="Imagen">
            <h2>1 · Imagen</h2>
            <button className="boton" disabled={!libre} onClick={() => void elegirImagen()}>{imagen ? 'Cambiar imagen…' : 'Elegir imagen…'}</button>
            {trabajo === 'examinar' && <p className="nota-vacia">Mirando la imagen…</p>}
            {imagen && <>
              <p className="grabar-nombre">{imagen.Nombre}</p>
              <p className="nota-vacia">{tam(imagen.Bytes)}{imagen.Tipo === 'directa' ? ' · copia directa' : ''}</p>
              {imagen.Tipo !== 'directa' && <p className="aviso-txt" role="alert">{imagen.Motivo}</p>}
            </>}
          </section>

          <section className="bloque" aria-label="Pendrives">
            <h2>2 · Pendrives</h2>
            {discos === null && <p className="nota-vacia">{trabajo === 'listar' ? 'Leyendo los discos…' : 'Esperando a que termine la otra operación…'}</p>}
            {discos && !lista.some((d) => !motivo(d, imagen)) && <p className="nota-vacia">No hay ningún pendrive que se pueda usar. Conecta uno y vuelve a leer.</p>}
            {iguales.length > 0 && <p className="aviso-txt" role="alert">{avisoGemelos(iguales)}</p>}
            <ul className="grabar-discos">
              {lista.map((d) => {
                const no = motivo(d, imagen)
                return <li key={d.Numero} className={no ? 'no' : undefined}>
                  <label>
                    <input type="checkbox" disabled={!!no || !libre} checked={!no && marcados.includes(d.Numero)} onChange={(e) => { setAviso(''); setMarcados((m) => (e.target.checked ? [...m, d.Numero] : m.filter((x) => x !== d.Numero))) }} />
                    <span><b>{d.Nombre}</b>{d.Grande && !no && <em className="grande-usb">grande</em>}<span className="sub-linea">{queEs(d)}</span>{no && <span className="sub-linea motivo">🔒 {no}</span>}</span>
                  </label>
                </li>
              })}
            </ul>
            <button className="boton" disabled={!libre} onClick={() => { setError(''); setAviso(''); listar() }}>Volver a leer los discos</button>
          </section>

          <section className="bloque" aria-label="Grabar">
            <h2>3 · Grabar</h2>
            <button className="boton peligro-b grande" disabled={!listo} onClick={() => { setFrase(''); setPidiendo(true) }}>{n ? `Grabar ${cuantos}…` : 'Grabar…'}</button>
            <label className="casilla"><input type="checkbox" checked={comprobar} disabled={!libre} onChange={(e) => setComprobar(e.target.checked)} /><span>Comprobar al terminar<span className="sub-linea">Relee cada pendrive entero. Tarda más.</span></span></label>
            {!imagen && <p className="nota-vacia">Elige primero la imagen.</p>}
            {imagen?.Tipo === 'directa' && !n && <p className="nota-vacia">Marca al menos un pendrive.</p>}
            {n > 4 && <p className="nota-vacia">Se graban 4 a la vez; el resto espera turno.</p>}
          </section>
        </div>
      </>}

      {filas && <>
        <h2 className="titulo-paso">{resumen ? 'Resultado' : 'Grabando'}{imagen ? ` · ${imagen.Nombre}` : ''}</h2>
        {resumen && <Veredicto tono={resumen.fallidos ? 'error' : resumen.cancelados ? 'aviso' : 'ok'} titulo={hechos}>{resumen.correctos ? 'Saca los correctos con «Quitar hardware de forma segura» y prueba a arrancar con uno.' : 'Ningún pendrive ha quedado listo.'}</Veredicto>}
        <ul className="grabar-filas">
          {filas.map((f) => <li key={f.disco.Numero} className={f.estado}>
            <div className="quien"><b>{f.disco.Nombre}</b><span>{queEs(f.disco)}</span></div>
            <Medidor valor={total(f, comprobar)} tono={f.estado === 'fallo' ? 'error' : f.estado === 'correcto' ? 'ok' : undefined} etiqueta={`Avance de ${f.disco.Nombre}`} rol="progressbar" />
            <span className="num pct">{Math.floor(total(f, comprobar))} %</span>
            <span className="estado">{textoEstado(f)}</span>
            <span className="num velocidad">{f.estado === 'grabando' && f.velocidad > 0 ? `${(f.velocidad / 1024 ** 2).toLocaleString('es-ES', { maximumFractionDigits: 1 })} MB/s` : ''}</span>
            {f.lineas.length > 0 && <details><summary>Registro</summary><pre>{f.lineas.join('\n')}</pre></details>}
          </li>)}
        </ul>
        <div className="acciones-clon">
          {!resumen ? <><span className="nota-vacia">No saques ningún pendrive.</span><button className="boton empuja" onClick={() => setCortando(true)}>Cancelar</button></> : <>
            <button className="boton" disabled={!libre} onClick={() => { setError(''); listar() }}>Volver al principio</button>
            {resumen.fallidos > 0 && <button className="boton principal-b grande empuja" disabled={!libre} onClick={repetirFallidos}>Repetir los fallidos</button>}
          </>}
        </div>
      </>}

      <dialog ref={dialogo} className="frase" onCancel={(e) => { e.preventDefault(); setPidiendo(false) }} aria-labelledby="dlg-grabar">
        <h2 id="dlg-grabar">{n === 1 ? 'Se va a borrar 1 pendrive' : `Se van a borrar ${n} pendrives`}</h2>
        <ul>{elegidos.map((d) => <li key={d.Numero}><b>{d.Nombre}</b> · {queEs(d)}{d.Grande ? ' · disco grande: comprueba que es el que quieres' : ''}</li>)}</ul>
        {igualesElegidos.length > 0 && <p className="aviso-txt">{avisoGemelos(igualesElegidos)}</p>}
        <p>Se escribirá <b>{imagen?.Nombre}</b>. Lo que haya en ellos se pierde y no se puede deshacer. Para continuar escribe exactamente: <code>{fraseTanda(n)}</code></p>
        <input value={frase} onChange={(e) => setFrase(e.target.value)} aria-label="Frase de confirmación" autoComplete="off" spellCheck={false} />
        <div className="pie-dialogo">
          <button className="boton" autoFocus onClick={() => setPidiendo(false)}>Cancelar</button>
          <button className="boton peligro-b" disabled={!listo || frase !== fraseTanda(n)} onClick={grabar}>Borrar y grabar</button>
        </div>
      </dialog>
      <dialog ref={dialogoCortar} onCancel={(e) => { e.preventDefault(); setCortando(false) }} aria-labelledby="dlg-cortar-usb">
        <h2 id="dlg-cortar-usb">¿Cortar la grabación?</h2>
        <p>Los pendrives que no hayan terminado quedarán inservibles hasta volver a grabarlos.</p>
        <div className="pie-dialogo">
          <button className="boton" autoFocus onClick={() => setCortando(false)}>Seguir</button>
          <button className="boton peligro-b" onClick={() => { setCortando(false); void window.clonador.cancelarGrabado() }}>Cortar</button>
        </div>
      </dialog>
    </div>
  )
}
