import { useEffect, useRef, useState } from 'react'
import logo from '../../renderer/src/recursos/logo-clonador.png'
import { ErrorBoundary, Medidor, PageHeader, Veredicto } from '../../renderer/src/componentes/Basicos'
import type { Disco, Fin, Mapa, PlanClon } from '../preload'
import { BotonApoyo, NotaApoyo } from '../../renderer/src/componentes/Apoyo'
import Particiones from './Particiones'
import Grabar from './Grabar'
import { tam } from './BarraDisco'
import { Pasos, PlanDibujado, Registro, TarjetaDisco } from './Clonar'

const limpiar = (e: unknown) => String(e).replace(/^Error: (Error invoking remote method '[^']+': )?(Error: )?/, '')
const serieCorta = (d: Disco) => (d.Serie ? `serie …${d.Serie.slice(-8)}` : 'sin serie')
const textoDisco = (d: Disco) => `${d.Numero} · ${d.Nombre} · ${d.GB} GB · ${d.Bus || d.Estilo} · ${serieCorta(d)}${d.Letras ? ` · ${d.Letras}:` : ''}${d.Sistema ? ' · Windows en marcha' : ''}${d.Kit ? ' · este kit' : ''}`
const MAX_LINEAS = 3000
type Pestana = 'inicio' | 'clonar' | 'particiones' | 'grabar'
const NOMBRE_PESTANA: Record<Pestana, string> = { inicio: 'Inicio', clonar: 'Clonar disco', particiones: 'Particiones', grabar: 'Grabar USB' }
// Las tarjetas de la pantalla de inicio: qué quiere hacer quien abre la app y qué se juega
const TAREAS: { id: Exclude<Pestana, 'inicio'>; titulo: string; que: string; ojo: string }[] = [
  { id: 'clonar', titulo: 'Cambiar de disco', que: 'Pasar Windows a un disco nuevo, aunque sea más pequeño.', ojo: 'El disco de destino se borra entero.' },
  { id: 'grabar', titulo: 'Preparar pendrives', que: 'Grabar una imagen de Linux o de rescate en varios USB a la vez.', ojo: 'Los pendrives se borran enteros.' },
  { id: 'particiones', titulo: 'Organizar discos', que: 'Crear, formatear, ampliar o borrar particiones.', ojo: 'Casi ningún cambio tiene vuelta atrás.' }
]
type Par = { o: number; d: number; oId: string; dId: string; carpeta: string; extra: 'Windows' | 'Datos'; soloSistema: boolean }
type Resultado = { tono: 'ok' | 'aviso' | 'error'; titulo: string; detalle: string }
const NOMBRE_FASE = ['', 'Instantánea de Windows', 'Capturando Windows', 'Preparando el destino', 'Aplicando la imagen', 'Copiando datos y recuperación', 'Arranque']
const hms = (s: number) => `${Math.floor(s / 3600) ? `${Math.floor(s / 3600)} h ` : ''}${Math.floor((s % 3600) / 60)} min ${s % 60} s`

export default function App() {
  const [oscuro, setOscuro] = useState(true)
  const [hayScript, setHayScript] = useState(true)
  const [hayParticiones, setHayParticiones] = useState(false)
  const [hayGrabador, setHayGrabador] = useState(false)
  const [pestana, setPestana] = useState<Pestana>('inicio')
  const [grabando, setGrabando] = useState(false)   // «Grabar USB» está leyendo o escribiendo
  const grabandoRef = useRef(false)   // lo mismo, al momento: su efecto corre antes que el del mapa en el mismo repintado
  const [particionando, setParticionando] = useState(false)
  const [discos, setDiscos] = useState<Disco[] | null>(null)
  const [mapa, setMapa] = useState<Mapa | null>(null)
  const [paso, setPaso] = useState(1)
  const [origen, setOrigen] = useState('')
  const [destino, setDestino] = useState('')
  const [carpeta, setCarpeta] = useState('')
  const [lineas, setLineas] = useState<string[]>([])
  const [ocupado, setOcupado] = useState(false)
  const [op, setOp] = useState('')
  const [simOk, setSimOk] = useState<Par | null>(null)   // el último par simulado con éxito: «Clonar de verdad» solo se abre para ese mismo par
  const [plan, setPlan] = useState<PlanClon | null>(null)
  const [resultado, setResultado] = useState<Resultado | null>(null)
  const [verRegistro, setVerRegistro] = useState(false)
  const [pie, setPie] = useState('')
  const [pidiendo, setPidiendo] = useState(false)
  const [cortando, setCortando] = useState(false)
  const [frase, setFrase] = useState('')
  const [extra, setExtra] = useState<'Windows' | 'Datos'>('Windows')
  const [soloSistema, setSoloSistema] = useState(false)
  const [fase, setFase] = useState(0)
  const [pct, setPct] = useState<number | null>(null)
  const [espera, setEspera] = useState('')
  const [segundos, setSegundos] = useState(0)
  const [apoyo, setApoyo] = useState(false)
  const donar = () => void window.clonador.donar()
  const opRef = useRef('')
  const parLanzado = useRef<Par | null>(null)
  const mapaPedido = useRef(false)
  const pasoAnterior = useRef(1)
  const dialogo = useRef<HTMLDialogElement>(null)
  const dialogoCortar = useRef<HTMLDialogElement>(null)
  const ponOp = (x: string) => { opRef.current = x; setOp(x) }

  const o = origen === '' ? null : Number(origen), d = destino === '' ? null : Number(destino)
  const dO = discos?.find((x) => x.Numero === o) ?? null, dD = discos?.find((x) => x.Numero === d) ?? null
  const par: Par | null = dO && dD ? { o: dO.Numero, d: dD.Numero, oId: dO.Id, dId: dD.Id, carpeta: carpeta.trim(), extra: soloSistema ? 'Windows' : extra, soloSistema } : null
  const mismoPar = (a: Par | null, b: Par | null) => !!a && !!b && a.o === b.o && a.d === b.d && a.oId === b.oId && a.dId === b.dId && a.carpeta === b.carpeta && a.extra === b.extra && a.soloSistema === b.soloSistema
  const fraseNecesaria = d === null ? '' : `BORRAR DISCO ${d}`
  const gemelo = !!dD && !!discos && discos.some((x) => x.Numero !== dD.Numero && x.Nombre === dD.Nombre && x.GB === dD.GB)
  const delMapa = (x: Disco | null) => (x ? mapa?.discos.find((m) => m.id === x.Id && m.numero === x.Numero) ?? null : null)
  // Cambiar discos u opciones deja sin valor lo simulado: ni plan viejo en pantalla ni permiso para clonar
  const invalidar = () => { setSimOk(null); setPlan(null); setResultado(null) }

  useEffect(() => {
    void window.clonador.estado().then((e) => {
      setHayScript(e.hayScript); setApoyo(e.apoyo); setHayParticiones(e.hayParticiones); setHayGrabador(e.hayGrabador)
      if (!e.hayParticiones && !e.hayGrabador) setPestana('clonar')   // con una sola cosa que hacer no hay nada que elegir
      if (e.tema !== 'sistema') { setOscuro(e.tema === 'oscuro'); return }
      const mq = window.matchMedia('(prefers-color-scheme: dark)')
      setOscuro(mq.matches)
      mq.addEventListener('change', (ev) => setOscuro(ev.matches))   // vive lo que la ventana: no hace falta quitarlo
    })
  }, [])
  useEffect(() => { document.documentElement.dataset.tema = oscuro ? 'oscuro' : 'claro' }, [oscuro])
  useEffect(() => {
    const quitar = [
      window.clonador.alLinea((l) => { if (opRef.current && opRef.current !== 'listar' && opRef.current !== 'mapa') setLineas((a) => [...a, l].slice(-MAX_LINEAS)) }),   // sin operación propia, las líneas son de particiones
      window.clonador.alDiscos(setDiscos),
      window.clonador.alParticiones((m) => { if (m.t === 'mapa') setMapa(m) }),
      window.clonador.alPlan((p) => { if (opRef.current === 'simular') setPlan(p) }),
      window.clonador.alFase((n) => { setFase((a) => Math.max(a, n)); setPct(null) }),
      window.clonador.alAvance(setPct),
      window.clonador.alEspera(setEspera),
      window.clonador.alFin((f: Fin) => {
        if (f.op.startsWith('usb-')) return   // de «Grabar USB»: lo atiende su pestaña
        setEspera('')
        if (f.op.startsWith('particiones')) { if (opRef.current === 'mapa') { setOcupado(false); ponOp('') } return }   // si no es nuestro mapa, lo atiende la pestaña de particiones
        if (f.op === 'listar') { setOcupado(false); ponOp(''); if (f.codigo !== 0) { setDiscos((x) => x ?? []); setPie(f.cancelado ? 'Windows no responde al leer los discos: desconecta el disco o pendrive que falle y pulsa «Volver a leer los discos».' : 'No se pudieron leer los discos (hace falta administrador).') } return }
        if (f.op === 'limpiar') { setOcupado(false); ponOp(''); setPie(f.codigo === 0 ? 'Cancelado y limpiado.' : 'La limpieza de restos terminó con errores: mira el registro.'); if (f.codigo !== 0) setVerRegistro(true); return }
        const sim = f.op === 'simular'
        if (f.cancelado) { setOcupado(true); ponOp('limpiar') }   // el proceso principal limpia enseguida lo que deja el corte: hasta entonces no se admite otra operación
        else { setOcupado(false); ponOp('') }
        setPct(null)
        setResultado(f.cancelado ? { tono: 'aviso', titulo: 'Cancelado', detalle: sim ? 'No se ha cambiado nada.' : 'El disco origen no se ha modificado. Si ya había empezado a escribir, el destino puede haber quedado a medias: repite el clonado.' }
          : f.codigo === 0 ? { tono: 'ok', titulo: sim ? 'La simulación encaja' : 'Clonado terminado', detalle: sim ? 'No se ha cambiado nada. Si el plan es el que quieres, pulsa «Clonar de verdad…».' : 'Falta la prueba definitiva: arrancar el equipo con el disco nuevo.' }
          : { tono: 'error', titulo: sim ? 'No se puede clonar así' : 'El clonado falló', detalle: sim ? 'No se ha cambiado nada. Abajo tienes los motivos.' : 'El disco origen no se ha modificado. Mira en el registro si el destino llegó a tocarse y repite.' })
        if (sim && f.codigo === 0 && !f.cancelado) setSimOk(parLanzado.current)
        if (f.codigo !== 0 && !f.cancelado) setVerRegistro(true)
        setPie(f.cancelado ? 'Cancelado: limpiando restos…' : f.codigo === 0 ? 'Terminado.' : 'Terminó con errores.')
      })
    ]
    ponOp('listar'); setOcupado(true)
    void window.clonador.correr({ op: 'listar' }).then((r) => { if (!r.ok) { setOcupado(false); ponOp(''); setDiscos([]); setPie(r.mensaje) } })
    return () => quitar.forEach((q) => q())
  }, [])
  // El mapa de particiones solo sirve para dibujar: se lee después de la lista (solo cabe un proceso a la vez) y, si falla, se sigue sin él
  useEffect(() => {
    if (!hayParticiones || !discos?.length || ocupado || particionando || grabandoRef.current || mapaPedido.current) return
    mapaPedido.current = true
    ponOp('mapa'); setOcupado(true)
    const fallo = () => { setOcupado(false); ponOp('') }
    window.clonador.particiones({ accion: 'mapa' }).then((r) => { if (!r.ok) fallo() }, fallo)
  }, [hayParticiones, discos, ocupado, particionando, grabando])
  useEffect(() => {   // tiempo transcurrido mientras simula o clona
    if (op !== 'simular' && op !== 'ejecutar') return
    const t0 = Date.now(); setSegundos(0)
    const id = setInterval(() => setSegundos(Math.floor((Date.now() - t0) / 1000)), 1000)
    return () => clearInterval(id)
  }, [op])
  useEffect(() => {   // al cambiar de paso, arriba del todo y el foco en su título
    if (pasoAnterior.current === paso) return
    pasoAnterior.current = paso
    document.querySelector('.principal')?.scrollTo(0, 0)
    document.querySelector<HTMLElement>('.titulo-paso')?.focus()
  }, [paso])
  useEffect(() => {
    const el = dialogo.current
    if (!el) return
    if (pidiendo && !el.open) el.showModal()
    if (!pidiendo && el.open) el.close()
  }, [pidiendo])
  useEffect(() => {
    const el = dialogoCortar.current
    if (!el) return
    if (cortando && !el.open) el.showModal()
    if (!cortando && el.open) el.close()
  }, [cortando])

  const lanzar = async (tipo: 'simular' | 'ejecutar', confirmo?: string) => {
    if (!par || opRef.current) return   // una sola operación a la vez
    parLanzado.current = par
    if (tipo === 'ejecutar') setSimOk(null)   // cada clonado de verdad exige una simulación nueva
    else setPlan(null)
    setPaso(tipo === 'simular' ? 3 : 4)
    ponOp(tipo); setLineas([]); setResultado(null); setVerRegistro(false); setOcupado(true); setFase(0); setPct(null)
    setPie(tipo === 'simular' ? 'Simulando…' : 'Clonando: tarda; no desconectes ni apagues nada.')
    const noEmpieza = (detalle: string) => { setOcupado(false); ponOp(''); setPie(detalle); setResultado({ tono: 'error', titulo: 'No se pudo empezar', detalle }) }
    try {
      const r = await window.clonador.correr({ op: tipo, origen: par.o, destino: par.d, origenId: par.oId, destinoId: par.dId, carpeta: par.carpeta || undefined, extra: par.extra, soloSistema: par.soloSistema, confirmo })
      if (!r.ok) noEmpieza(r.mensaje)
    } catch (e) { noEmpieza(limpiar(e)) }
  }
  const elegirCarpeta = async () => { try { const c = await window.clonador.carpeta(); if (c) { setCarpeta(c); invalidar() } } catch (e) { setPie(limpiar(e)) } }
  const refrescar = () => {
    // Los números de disco pueden cambiar al conectar o quitar un USB: tras volver a leer hay que elegir de nuevo
    setOrigen(''); setDestino(''); invalidar(); setMapa(null); mapaPedido.current = false; setLineas([]); setPaso(1)
    ponOp('listar'); setOcupado(true); setDiscos(null)
    void window.clonador.correr({ op: 'listar' }).then((r) => { if (!r.ok) { setOcupado(false); ponOp(''); setDiscos([]); setPie(r.mensaje) } })
  }
  const guardar = async () => { try { setPie(`Registro guardado en ${await window.clonador.guardarRegistro(lineas)}`) } catch (e) { setPie(limpiar(e)) } }

  const hay = (k: Pestana) => (k === 'particiones' ? hayParticiones : k === 'grabar' ? hayGrabador : true)
  const mismo = o !== null && o === d
  const listo = !!par && !mismo && !ocupado && !particionando && !grabando
  const puedeClonar = listo && mismoPar(par, simOk)
  const corriendo = ocupado && (op === 'simular' || op === 'ejecutar')
  const eligiendo = !!discos && (!ocupado || op === 'mapa')   // mientras llega el mapa ya se puede ir eligiendo
  const planVisto = plan && plan.origen === o && plan.destino === d ? plan : null
  const dDm = delMapa(dD)
  const conAviso = lineas.filter((l) => l.includes('⚠') && !l.includes('La prueba definitiva'))
  const avisos = <>
    {discos && discos.length < 2 && <p className="aviso-txt" role="alert">Hace falta al menos otro disco conectado para clonar.</p>}
    {mismo && <p className="aviso-txt" role="alert">El origen y el destino son el mismo disco.</p>}
    {gemelo && <p className="aviso-txt" role="alert">Hay otro disco idéntico conectado (mismo modelo y tamaño): comprueba la serie y que el destino es el que quieres borrar.</p>}
    {dD?.TieneWindows && <p className="aviso-txt" role="alert">El disco destino tiene un Windows instalado y se va a borrar. Comprueba que no es el que quieres conservar.</p>}
    {dD?.USB && <p className="aviso-txt" role="alert">El destino es un disco USB: casi siempre es un error, y el clonado será lento. Asegúrate de que es el disco nuevo.</p>}
  </>
  const registro = <Registro lineas={lineas} abierto={verRegistro} alAbrir={setVerRegistro} alGuardar={() => void guardar()} />

  return (
    <div className="app simple">
      <div className="barra-titulo"><img src={logo} alt="" /><b>Nitrit0 Disk</b></div>
      <main className="principal">
        <ErrorBoundary>
          {pestana !== 'inicio' && (hayParticiones || hayGrabador) && <div className="solapas-twin" role="tablist" aria-label="Qué quieres hacer">
            {(['inicio', 'clonar', 'particiones', 'grabar'] as const).filter(hay).map((k) => <button key={k} role="tab" aria-selected={pestana === k} onClick={() => setPestana(k)}>{NOMBRE_PESTANA[k]}</button>)}
          </div>}
          {pestana === 'inicio' && <div className="pagina">
            <PageHeader acciones={apoyo && <BotonApoyo alPulsar={donar} />} titulo="¿Qué quieres hacer?" subtitulo="Elige y te llevo directo. Luego puedes cambiar desde las pestañas de arriba." />
            <ul className="elige-tarea">{TAREAS.filter((t) => hay(t.id)).map((t) => <li key={t.id}><button onClick={() => setPestana(t.id)}><b>{t.titulo}</b><span>{t.que}</span><em>{t.ojo}</em></button></li>)}</ul>
          </div>}
          {hayParticiones && <Particiones visible={pestana === 'particiones'} alOcupar={(si) => { setParticionando(si); if (!si) return; if (paso < 4) invalidar(); else setSimOk(null) }} ocupadoFuera={ocupado || grabando} />}
          {hayGrabador && <Grabar visible={pestana === 'grabar'} alOcupar={(si) => { grabandoRef.current = si; setGrabando(si); if (si) setSimOk(null) }} ocupadoFuera={ocupado || particionando} />}
          <div className="pagina clonar" hidden={pestana !== 'clonar'}>
            {paso === 1 && <PageHeader acciones={apoyo && <BotonApoyo alPulsar={donar} />} titulo="Clonar disco" subtitulo="Copia un Windows (GPT/UEFI) a otro disco, incluso más pequeño, y deja el arranque listo. El disco origen no se modifica." />}
            <Pasos actual={paso} hecho={paso === 4 && resultado?.tono === 'ok'} />
            {!hayScript && <p className="aviso-txt" role="alert">Este pack no lleva Clonar_Disco.ps1: el clonado es solo del pack personal.</p>}

            {paso === 1 && <>
              <h2 className="titulo-paso" tabIndex={-1}>Elige los discos</h2>
              <div className="pareja">
                <TarjetaDisco rol="origen" discos={discos} elegido={dO} mapa={delMapa(dO)} activo={eligiendo} otro={d} alElegir={(n) => { setOrigen(n); invalidar() }} />
                <span className="flecha" aria-hidden="true">→</span>
                <TarjetaDisco rol="destino" discos={discos} elegido={dD} mapa={dDm} activo={eligiendo} otro={o} alElegir={(n) => { setDestino(n); invalidar() }} />
              </div>
              {avisos}
              <div className="acciones-clon">
                <button className="boton" disabled={ocupado || particionando || grabando} onClick={refrescar}>Volver a leer los discos</button>
                <button className="boton principal-b grande empuja" disabled={!par || mismo} onClick={() => setPaso(2)}>Siguiente</button>
              </div>
            </>}

            {paso === 2 && <>
              <h2 className="titulo-paso" tabIndex={-1}>Opciones</h2>
              <fieldset className="opciones-clon">
                <legend>Qué se copia</legend>
                <label className="casilla"><input type="radio" name="que" checked={!soloSistema} onChange={() => { setSoloSistema(false); invalidar() }} /><span>Todo<span className="sub-linea">Windows, arranque, recuperación y las particiones de datos con letra.</span></span></label>
                <label className="casilla"><input type="radio" name="que" checked={soloSistema} onChange={() => { setSoloSistema(true); invalidar() }} /><span>Solo el sistema<span className="sub-linea">Windows, arranque y recuperación. Los datos se quedan en el disco antiguo.</span></span></label>
              </fieldset>
              <fieldset className="opciones-clon" disabled={soloSistema}>
                <legend>Si el disco nuevo es mayor, el espacio que sobra va a…</legend>
                <label className="casilla"><input type="radio" name="extra" checked={soloSistema || extra === 'Windows'} onChange={() => { setExtra('Windows'); invalidar() }} /><span>Windows (C:)<span className="sub-linea">Lo normal.</span></span></label>
                <label className="casilla"><input type="radio" name="extra" checked={!soloSistema && extra === 'Datos'} onChange={() => { setExtra('Datos'); invalidar() }} /><span>La última partición de datos<span className="sub-linea">Windows conserva lo que necesita.</span></span></label>
              </fieldset>
              <section className="bloque" aria-label="Imagen temporal">
                <h2>Imagen temporal</h2>
                <div className="carpeta">
                  <input value={carpeta} onChange={(e) => { setCarpeta(e.target.value); invalidar() }} placeholder="Vacío = elegir sola un disco con sitio libre" aria-label="Carpeta para la imagen temporal" spellCheck={false} />
                  <button className="boton" onClick={() => void elegirCarpeta()}>Examinar…</button>
                </div>
                <p className="nota-vacia">Windows se captura en una imagen temporal (más o menos lo que ocupa) en OTRO disco que no sea ni el origen ni el destino; se borra al terminar. El destino no se toca hasta que la imagen está hecha.</p>
              </section>
              <div className="acciones-clon">
                <button className="boton" onClick={() => setPaso(1)}>Atrás</button>
                <span className="nota-vacia empuja">Simular no cambia nada.</span>
                <button className="boton principal-b grande" disabled={!listo || !hayScript} onClick={() => void lanzar('simular')}>Simular y revisar</button>
              </div>
            </>}

            {paso === 3 && dO && dD && <>
              <h2 className="titulo-paso" tabIndex={-1}>Revisa antes de clonar</h2>
              {resultado && <Veredicto tono={resultado.tono} titulo={resultado.titulo}>{resultado.detalle}</Veredicto>}
              {corriendo && <section className="bloque" aria-label="Simulando"><h2>Simulando · {hms(segundos)}</h2><Medidor valor={0} etiqueta="Simulando" indeterminado /></section>}
              {!corriendo && !resultado && !planVisto && <p className="nota-vacia">Lo simulado ya no vale. Pulsa «Simular otra vez».</p>}
              {planVisto && planVisto.bloqueos.length > 0 && <section className="caja-aviso error" aria-label="Por qué no se puede"><h3>Por qué no se puede</h3><ul>{planVisto.bloqueos.map((x) => <li key={x}>{x}</li>)}</ul></section>}
              <div className="pareja resumen">
                <div className="caja-disco origen"><h3>Origen · no se modifica</h3><p>{textoDisco(dO)}</p></div>
                <span className="flecha" aria-hidden="true">→</span>
                <div className="caja-disco destino"><h3>Destino · se borra entero</h3><p>{textoDisco(dD)}</p></div>
              </div>
              <section className="caja-aviso error" aria-label="Lo que se borra">
                <h3>Se borrará todo el disco {dD.Numero}</h3>
                {dDm?.particiones.length ? <ul>{dDm.particiones.map((p) => <li key={p.offset}>{p.letra ? `${p.letra}: ${p.etiqueta}` : `Partición ${p.numero}`} · {tam(p.bytes)}{p.sistema ? ` · ${p.sistema}` : ''}</li>)}</ul> : <p>{dD.Letras ? `Unidades ${dD.Letras}:` : 'No se han podido enumerar sus particiones.'}</p>}
                <p>Se borra el disco completo, salga o no en esta lista.</p>
              </section>
              {planVisto && !planVisto.bloqueos.length && <PlanDibujado plan={planVisto} />}
              {planVisto && planVisto.avisos.length > 0 && <section className="caja-aviso aviso" aria-label="Antes de continuar"><h3>Antes de continuar</h3><ul>{planVisto.avisos.map((x) => <li key={x}>{x}</li>)}</ul></section>}
              {avisos}
              {apoyo && resultado?.tono === 'ok' && <NotaApoyo alPulsar={donar} />}
              {registro}
              <div className="acciones-clon">
                <button className="boton" disabled={corriendo} onClick={() => setPaso(2)}>Atrás</button>
                {corriendo ? <button className="boton empuja" onClick={() => setCortando(true)}>Cancelar</button> : <>
                  <button className="boton empuja" disabled={!listo || !hayScript} onClick={() => void lanzar('simular')}>Simular otra vez</button>
                  <button className="boton peligro-b grande" disabled={!puedeClonar || !hayScript} title={listo && !puedeClonar ? 'Primero simula este mismo par de discos' : undefined} onClick={() => { setFrase(''); setPidiendo(true) }}>Clonar de verdad…</button>
                </>}
              </div>
            </>}

            {paso === 4 && <>
              <h2 className="titulo-paso" tabIndex={-1}>{corriendo ? 'Clonando' : 'Resultado'}</h2>
              {dO && dD && <p className="nota-vacia">Disco {dO.Numero} ({dO.Nombre}) → disco {dD.Numero} ({dD.Nombre})</p>}
              {corriendo && <section className="bloque avance-clon" aria-label="Avance">
                <h2>Paso {fase || 1} de 6{NOMBRE_FASE[fase] ? ` · ${NOMBRE_FASE[fase]}` : ''} · {hms(segundos)}</h2>
                <Medidor valor={Math.max(0, fase - 1)} max={6} etiqueta="Pasos terminados" rol="progressbar" />
                {pct !== null && <><p className="porcentaje num">{pct.toLocaleString('es-ES', { maximumFractionDigits: 1 })} %</p><Medidor valor={pct} etiqueta={`Avance de «${NOMBRE_FASE[fase] || 'este paso'}»`} rol="progressbar" /></>}
                <p className="nota-vacia">Los pasos 2 y 4 (capturar y aplicar Windows) son los largos. No desconectes los discos ni apagues el equipo.</p>
              </section>}
              {resultado && <Veredicto tono={resultado.tono} titulo={resultado.titulo}>{resultado.detalle}{segundos > 0 ? ` Duración: ${hms(segundos)}.` : ''}</Veredicto>}
              {!corriendo && resultado?.tono === 'ok' && <>
                {conAviso.length > 0 && <section className="caja-aviso aviso" aria-label="Avisos del clonado"><h3>Avisos durante el clonado</h3><ul>{conAviso.map((x, i) => <li key={i}>{x.replace(/^\s*⚠️?\s*/, '')}</li>)}</ul></section>}
                <section className="bloque" aria-label="Ahora"><h2>Qué hacer ahora</h2>
                  <ol className="siguientes">
                    <li>Apaga el equipo.</li>
                    <li>Desconecta el disco antiguo, o elige el nuevo en el menú de arranque de la BIOS.</li>
                    <li>Enciende y comprueba que Windows arranca y que están tus archivos.</li>
                    <li>Si el origen tenía BitLocker, vuelve a activarlo. Si «reagentc /info» dice Deshabilitado, ejecuta «reagentc /enable».</li>
                  </ol>
                </section>
                {apoyo && <NotaApoyo alPulsar={donar} />}
              </>}
              {registro}
              <div className="acciones-clon">
                {corriendo ? <button className="boton empuja" onClick={() => setCortando(true)}>Cancelar</button>
                  : <button className="boton principal-b grande empuja" disabled={ocupado || particionando || grabando} onClick={refrescar}>Volver al principio</button>}
              </div>
            </>}
            {espera && <Veredicto tono="aviso" titulo="Esperando un disco">{espera} No cierres la app: sigue sola en cuanto vuelva el mismo disco.</Veredicto>}
          </div>
        </ErrorBoundary>
      </main>
      <dialog ref={dialogo} className="frase" onCancel={(e) => { e.preventDefault(); setPidiendo(false) }} aria-labelledby="dlg-clon">
        <h2 id="dlg-clon">Confirmar borrado del disco destino</h2>
        <p><b>Origen (no se modifica):</b> {dO ? textoDisco(dO) : ''}</p>
        <p><b>Destino (SE BORRA ENTERO):</b> {dD ? textoDisco(dD) : ''}</p>
        {dD?.TieneWindows && <p className="aviso-txt">El destino tiene un Windows instalado: se perderá.</p>}
        <p>Mientras dura se desactivan la suspensión de USB y de discos, y se restaura al terminar. No cierres la tapa del portátil ni desconectes nada.</p>
        <p>No se puede deshacer. Para continuar escribe exactamente: <code>{fraseNecesaria}</code></p>
        <input value={frase} onChange={(e) => setFrase(e.target.value)} aria-label="Frase de confirmación" autoComplete="off" spellCheck={false} />
        <div className="pie-dialogo">
          <button className="boton" autoFocus onClick={() => setPidiendo(false)}>Cancelar</button>
          <button className="boton peligro-b" disabled={frase !== fraseNecesaria || !fraseNecesaria || !puedeClonar} onClick={() => { setPidiendo(false); void lanzar('ejecutar', frase) }}>Borrar y clonar</button>
        </div>
      </dialog>
      <dialog ref={dialogoCortar} onCancel={(e) => { e.preventDefault(); setCortando(false) }} aria-labelledby="dlg-cortar">
        <h2 id="dlg-cortar">¿Cortar la operación?</h2>
        <p>Si ya estaba escribiendo en el destino, quedará a medias y habrá que repetir el clonado desde el principio. El disco origen no se modifica. Después se limpian los restos (imagen temporal, instantáneas).</p>
        <div className="pie-dialogo">
          <button className="boton" autoFocus onClick={() => setCortando(false)}>Seguir</button>
          <button className="boton peligro-b" onClick={() => { setCortando(false); void window.clonador.cancelar() }}>Cortar</button>
        </div>
      </dialog>
      <div className="pie-estado" role="status" aria-live="polite"><span>{pie}</span></div>
    </div>
  )
}
