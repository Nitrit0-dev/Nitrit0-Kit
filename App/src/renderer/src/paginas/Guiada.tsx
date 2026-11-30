import { useCallback, useEffect, useRef, useState } from 'react'
import { clasificar } from '../../../limpieza/renderer/conocidos'
import { Sello } from '../componentes/Basicos'
import type { Ejecucion } from '../tipos'

interface Cambio { id: string; pregunta: string; titulo: string; ambito: 'usuario' | 'pc'; estado: 'hecho' | 'pendiente' | 'nodisponible' }
interface Programa { id: string; nombre: string; orden: string }
interface Lectura { ok: boolean; mensaje?: string; admin: boolean; portatil: boolean; x3d: boolean; otraCuenta: { otra: boolean; proceso?: string; sesion?: string }; plan: string; cambios: Cambio[]; programas: Programa[]; temporales: number }
interface Resultado { sesion: string; reversibles: number; punto: 'no' | 'creado' | 'fallo'; hechos: string[]; fallos: { titulo: string; motivo: string }[] }

type Respuesta = 'si' | 'no'
interface Pregunta { id: string; titulo: string; texto: string; ahora: (d: Lectura) => string; ojo?: (d: Lectura) => string; si: [string, string]; no: [string, string]; recomendado?: boolean; resumen: string }
// El orden es el de la pantalla. Qué cambia cada una lo dice el motor (Puesta_Guiada_Para_App.ps1)
const PREGUNTAS: Pregunta[] = [
  { id: 'anuncios', titulo: '¿Quito los anuncios y las sugerencias de Windows?', texto: 'Son las recomendaciones del menú Inicio y la pantalla de bloqueo, las aplicaciones que se instalan solas y los resultados de internet al buscar en Inicio.',
    ahora: () => 'Ahora mismo Windows los está mostrando.', si: ['Sí, quítalos', 'Inicio y la pantalla de bloqueo quedan limpios.'], no: ['No, déjalos', 'Todo sigue como está.'], recomendado: true, resumen: 'sin anuncios ni sugerencias' },
  { id: 'efectos', titulo: '¿Prefieres que Windows vaya sin animaciones?', texto: 'Se quitan las transparencias y las animaciones de ventanas y barra de tareas. En equipos modestos se nota más ágil; se ve más sobrio.',
    ahora: () => 'Ahora mismo las animaciones están activadas.', si: ['Sí, más ágil', 'Ventanas y menús responden sin adornos.'], no: ['No, me gustan', 'Se mantiene el aspecto actual.'], resumen: 'sin animaciones ni transparencias' },
  { id: 'fondo', titulo: '¿Paro lo que trabaja por detrás sin pedirlo?', texto: 'Las aplicaciones de la Tienda y el navegador Edge siguen activos aunque no los uses.',
    ahora: () => 'Ahora mismo pueden seguir en segundo plano.', ojo: () => 'Los avisos de las aplicaciones de la Tienda (correo, mensajes) pueden dejar de llegar. Edge dirá que lo administra tu organización: es por este ajuste.',
    si: ['Sí, páralo', 'Quedan quietas hasta que las abras.'], no: ['No, las necesito', 'Seguirán avisando como ahora.'], resumen: 'nada de la Tienda ni Edge por detrás' },
  { id: 'datos', titulo: '¿Quieres que Windows envíe menos datos tuyos?', texto: 'Diagnóstico al mínimo, sin publicidad personalizada, sin historial de actividad y sin Copilot ni el análisis con IA.',
    ahora: () => 'Ahora mismo Windows envía datos opcionales.', ojo: () => 'Windows puede decir que algunos ajustes los administra tu organización: es por esto.', si: ['Sí, lo mínimo', 'Windows sigue funcionando igual.'], no: ['No, déjalo', 'Se mantiene lo que elegiste al instalar.'], recomendado: true, resumen: 'datos al mínimo' },
  { id: 'ubicacion', titulo: '¿Usas la ubicación en este equipo?', texto: 'La usan Mapas, el tiempo y «Encontrar mi dispositivo», que sirve para localizar un portátil perdido.',
    ahora: () => 'Ahora mismo está permitida.', ojo: () => 'Si la apagas, no podrás localizar el equipo si lo pierdes. Windows dirá que la administra tu organización y no podrás activarla desde Configuración: se recupera con «Deshacer».', si: ['No la uso, apágala', 'Ninguna aplicación sabrá dónde está.'], no: ['Sí la uso', 'Sigue activada.'], resumen: 'ubicación apagada' },
  { id: 'usb', titulo: '¿Se te corta el ratón, el mando o el audio USB?', texto: 'Windows puede dormir los puertos USB para ahorrar energía, y algunos aparatos no se despiertan bien.',
    ahora: () => 'Ahora mismo Windows puede suspenderlos.', ojo: (d) => (d.portatil ? 'Es un portátil: con batería se sigue ahorrando; solo cambia con el cargador puesto.' : ''), si: ['Sí, me pasa', 'Los puertos USB dejan de dormirse.'], no: ['No me pasa', 'Se queda como está.'], resumen: 'USB sin suspensión' },
  { id: 'juego', titulo: '¿Juegas en este equipo?', texto: 'Se activa el modo Juego, se quita la grabación en segundo plano y se pone un plan de energía de más rendimiento.',
    ahora: (d) => `Ahora mismo usa el plan ${d.plan}.`, ojo: (d) => (d.x3d ? 'Procesador Ryzen X3D: el plan de energía y la grabación de juegos se quedan como están, porque Windows los necesita para repartir sus núcleos.' : d.portatil ? 'Es un portátil: la batería durará menos.' : ''), si: ['Sí, prepáralo', 'Hay que reiniciar para terminar.'], no: ['No juego', 'Se queda como está.'], resumen: 'preparado para jugar' }
]
const MINIMO_TEMPORALES = 50 * 1024 * 1024   // por debajo no merece una pregunta
const tam = (b: number) => (b >= 1024 ** 3 ? `${(b / 1024 ** 3).toLocaleString('es-ES', { maximumFractionDigits: 1 })} GB` : `${Math.round(b / 1024 ** 2)} MB`)
const limpiar = (e: unknown) => String(e).replace(/^Error: (Error invoking remote method '[^']+': )?(Error: )?/, '')
const Alcance = ({ pc }: { pc: boolean }) => <Sello tipo={pc ? 'aviso' : 'gris'}>{pc ? 'todo el PC' : 'tu usuario'}</Sello>
const ambitoPrograma = (id: string) => /\|HKLM:/i.test(id)

type Fase = 'preguntas' | 'aplicando' | 'hecho' | 'deshaciendo' | 'deshecho'

/** Puesta a punto guiada (modo sencillo): una pregunta por pantalla, resumen y, solo entonces, se aplica. Saltar es no tocar. */
export default function Guiada({ visible, ejec, ocupado, alElevar }: { visible: boolean; ejec: Ejecucion | null; ocupado: boolean; alElevar: () => void }) {
  const [datos, setDatos] = useState<Lectura | null>(null)
  const [error, setError] = useState('')
  const [fase, setFase] = useState<Fase>('preguntas')
  const [paso, setPaso] = useState(0)   // 0 = presentación; después una pregunta por paso y al final el resumen
  const [resp, setResp] = useState<Record<string, Respuesta>>({})
  const [excluidos, setExcluidos] = useState<string[]>([])
  const [apagados, setApagados] = useState<string[]>([])
  const [temporales, setTemporales] = useState<Respuesta | null>(null)   // sin marcar de antemano: borrar no se puede deshacer
  const [punto, setPunto] = useState(true)
  const [enviando, setEnviando] = useState(false)   // entre el clic y el arranque no se admite otro clic
  const [aviso, setAviso] = useState('')
  const [sesion, setSesion] = useState('')
  const [res, setRes] = useState<Resultado | null>(null)
  const desde = useRef(0)   // solo cuenta el final de la ejecución que se acaba de pedir
  const caja = useRef<HTMLDivElement>(null)

  const leer = useCallback(() => {
    setDatos(null); setError('')
    window.kit.guiadaLeer()
      .then((r) => { const l = r as Lectura; if (l.ok) setDatos(l); else setError(l.mensaje ?? 'No se pudo mirar el equipo.') })
      .catch((e: unknown) => setError(limpiar(e)))
  }, [])
  // Cada vez que se vuelve a la presentación se lee de nuevo: lo hecho en otras pantallas ya no se pregunta
  useEffect(() => { if (visible && fase === 'preguntas' && paso === 0) leer() }, [visible, fase, paso, leer])
  useEffect(() => window.kit.alGuiada((m) => {
    if (m.t === 'inicio') setSesion(String(m.sesion))
    if (m.t === 'fin') setRes(m as unknown as Resultado)
  }), [])
  useEffect(() => {
    if (!ejec?.fin || ejec.t0 < desde.current) return
    if (fase === 'aplicando' && ejec.id === 'guiada') setFase('hecho')
    if (fase === 'deshaciendo' && ejec.id === 'Deshacer_Cambios.ps1') setFase('deshecho')
  }, [ejec, fase])
  useEffect(() => { caja.current?.querySelector<HTMLElement>('h1')?.focus() }, [paso, fase, !!datos])

  const reiniciarGuia = () => { setPaso(0); setFase('preguntas'); setResp({}); setExcluidos([]); setApagados([]); setTemporales(null); setPunto(true); setAviso(''); setSesion(''); setRes(null) }
  const marcar = (lista: string[], poner: (l: string[]) => void, id: string, dentro: boolean) => poner(dentro ? [...lista.filter((x) => x !== id), id] : lista.filter((x) => x !== id))

  const preguntas = datos ? PREGUNTAS.filter((q) => datos.cambios.some((c) => c.pregunta === q.id && c.estado === 'pendiente')) : []
  const hechas = datos ? PREGUNTAS.filter((q) => !preguntas.includes(q) && datos.cambios.some((c) => c.pregunta === q.id && c.estado === 'hecho')) : []
  const pasos: (Pregunta | 'programas' | 'temporales')[] = [...preguntas, ...(datos?.programas.length ? ['programas' as const] : []), ...(datos && datos.temporales >= MINIMO_TEMPORALES ? ['temporales' as const] : [])]
  const total = pasos.length
  const actual = paso >= 1 && paso <= total ? pasos[paso - 1] : null
  const elegidos = datos ? datos.cambios.filter((c) => c.estado === 'pendiente' && resp[c.pregunta] === 'si' && !excluidos.includes(c.id)) : []
  const programasFuera = datos ? datos.programas.filter((p) => apagados.includes(p.id)) : []
  const borrar = temporales === 'si' && !!datos && datos.temporales >= MINIMO_TEMPORALES
  const cuantos = elegidos.length + programasFuera.length + (borrar ? 1 : 0)
  const bloqueado = !!datos && (!datos.admin || datos.otraCuenta.otra)

  const aplicar = async () => {
    setAviso(''); setRes(null); setSesion(''); setEnviando(true); desde.current = Date.now()
    try {
      const r = await window.kit.guiadaAplicar({ cambios: elegidos.map((c) => c.id), programas: programasFuera.map((p) => p.id), temporales: borrar, punto })
      if (r.ok) setFase('aplicando'); else setAviso(r.mensaje)
    } catch (e) { setAviso(limpiar(e)) }
    finally { setEnviando(false) }
  }
  const deshacer = async () => {
    setAviso(''); desde.current = Date.now()
    const r = await window.kit.deshacerCambio(res?.sesion ?? sesion, true)
    if (r.ok) setFase('deshaciendo'); else setAviso(r.mensaje)
  }

  const respuesta = (valor: Respuesta, [titulo, texto]: [string, string], pulsada: boolean, recomendada: boolean, alPulsar: () => void) => (
    <button key={valor} className="respuesta" aria-pressed={pulsada} onClick={alPulsar}>
      {recomendada && <span className="sello acento">Recomendado</span>}<b>{titulo}</b><span>{texto}</span>
    </button>
  )
  const pie = (adelante: boolean, texto: string, alSeguir: () => void) => (
    <div className="pie-pasos"><button className="boton" onClick={() => setPaso(paso - 1)}>Atrás</button><button className={`boton${adelante ? ' principal-b' : ''}`} onClick={alSeguir}>{texto}</button></div>
  )
  const cabeza = (titulo: string, texto?: string) => <div className="pregunta"><h1 tabIndex={-1}>{titulo}</h1>{texto && <p>{texto}</p>}</div>
  const enCurso = (titulo: string) => {
    const p = ejec && !ejec.fin ? ejec.progreso : undefined
    return (<>
      {cabeza(titulo, 'No cierres la app.')}
      <div className="progreso" role="progressbar" aria-label={titulo} {...(p?.total ? { 'aria-valuenow': p.actual, 'aria-valuemax': p.total } : {})}>
        <div className={`progreso-relleno${p?.total ? '' : ' indeterminado'}`} style={p?.total ? { width: `${Math.round((p.actual / p.total) * 100)}%` } : undefined} />
      </div>
      <p className="guiada-nota" role="status">{p?.texto ?? 'Un momento…'}</p>
    </>)
  }

  let cuerpo
  if (fase === 'aplicando') cuerpo = enCurso('Aplicando los cambios…')
  else if (fase === 'deshaciendo') cuerpo = enCurso('Deshaciendo los cambios…')
  else if (fase === 'hecho') {
    const reversibles = res ? res.reversibles : sesion ? 1 : 0
    const mal = !res || (res.fallos.length > 0 && !res.hechos.length)
    cuerpo = (<>
      <div className={`veredicto ${mal ? 'error' : res.fallos.length ? 'aviso' : 'ok'}`}>
        <h1 tabIndex={-1}>{!res ? 'No ha terminado' : mal ? 'No se ha podido aplicar' : res.fallos.length ? 'Casi todo hecho' : 'Hecho'}</h1>
        <p>{!res ? `${ejec?.fin?.motivo ?? 'Se ha parado antes de acabar'}. Puede que algún cambio se haya quedado a medias.`
          : mal ? 'Ninguno de los cambios ha entrado.' : `${res.fallos.length ? 'El resto está aplicado.' : 'Los cambios están aplicados.'}${reversibles ? ' Reinicia el equipo cuando puedas para terminar.' : ''}`}</p>
        {res?.fallos.map((f) => <p key={f.titulo}>{f.titulo}: {f.motivo}</p>)}
        {res?.punto === 'fallo' && <p>Windows no dejó crear el punto de restauración. Se puede deshacer igualmente desde aquí.</p>}
      </div>
      {reversibles > 0 && <div className="caja-datos"><h2>Si algo no te convence</h2><p>Con «Deshacer estos cambios» vuelve todo a como estaba. Los temporales borrados no vuelven.</p></div>}
      {aviso && <div className="aviso-banda" role="alert">{aviso}</div>}
      <div className="pie-pasos">{reversibles > 0 ? <button className="boton" disabled={ocupado} onClick={() => void deshacer()}>Deshacer estos cambios</button> : <span />}<button className="boton principal-b" onClick={reiniciarGuia}>Terminar</button></div>
    </>)
  } else if (fase === 'deshecho') {
    const bien = ejec?.fin?.correcto === true
    cuerpo = (<>
      <div className={`veredicto ${bien ? 'ok' : 'aviso'}`}><h1 tabIndex={-1}>{bien ? 'Todo como estaba' : 'No se ha podido deshacer todo'}</h1>
        <p>{bien ? 'Los ajustes han vuelto a su sitio. Reinicia el equipo cuando puedas. Los temporales borrados no vuelven.' : 'Lo que falta queda anotado: puedes volver a intentarlo.'}</p></div>
      {aviso && <div className="aviso-banda" role="alert">{aviso}</div>}
      <div className="pie-pasos">{bien ? <span /> : <button className="boton" disabled={ocupado} onClick={() => void deshacer()}>Volver a intentarlo</button>}<button className="boton principal-b" onClick={reiniciarGuia}>Terminar</button></div>
    </>)
  } else if (!datos) {
    cuerpo = error
      ? (<>{cabeza('Puesta a punto guiada', error)}<div><button className="boton" onClick={leer}>Volver a intentarlo</button></div></>)
      : (<>{cabeza('Puesta a punto guiada', 'Estoy mirando cómo está tu equipo…')}<div className="progreso" role="progressbar" aria-label="Leyendo el equipo"><div className="progreso-relleno indeterminado" /></div></>)
  } else if (paso === 0) {
    cuerpo = (<>
      {cabeza('Puesta a punto guiada', total ? `${total} ${total === 1 ? 'pregunta corta' : 'preguntas cortas'} sobre cómo usas el equipo. Si no tienes clara alguna, sáltala y no se toca.` : 'No hay nada que preguntar: el equipo ya está como quedaría.')}
      {hechas.length > 0 && total > 0 && <div className="ahora"><span className="punto" />Esto ya está como quedaría y no te lo pregunto: {hechas.map((q) => q.resumen).join(', ')}.</div>}
      {datos.otraCuenta.otra && <div className="aviso-banda" role="alert">La app está abierta con otra cuenta ({datos.otraCuenta.proceso}) y el escritorio es de {datos.otraCuenta.sesion}. Ábrela con tu propia cuenta de administrador.</div>}
      {!datos.admin && <div className="aviso-banda">Para aplicar cambios hace falta permiso de administrador. <button className="boton" disabled={ocupado} onClick={alElevar}>Dar permiso</button></div>}
      {total > 0 && <>
        <div className="caja-datos"><h2>Cómo funciona</h2><p>Primero respondes. Al final ves la lista de cambios y decides si se aplican. Antes se crea un punto de restauración y después se puede deshacer.</p></div>
        <div className="pie-pasos"><span className="guiada-nota">Nada se cambia hasta que lo confirmes al final.</span><button className="boton principal-b grande" disabled={bloqueado} onClick={() => setPaso(1)}>Empezar</button></div>
      </>}
    </>)
  } else if (actual) {
    const avance = <div className="avance"><span>Pregunta {paso} de {total}</span><div className="progreso"><div className="progreso-relleno" style={{ width: `${Math.round((paso / total) * 100)}%` }} /></div></div>
    if (actual === 'programas') cuerpo = (<>
      {avance}{cabeza('¿Qué quieres que arranque con Windows?', 'Apagar uno no lo desinstala: solo deja de abrirse al encender.')}
      <div className="lista-guiada">{datos.programas.map((p) => {
        const c = clasificar(p.orden)
        return (
          <label key={p.id} className="fila-simple casilla"><input type="checkbox" checked={!apagados.includes(p.id)} onChange={(e) => marcar(apagados, setApagados, p.id, !e.target.checked)} />
            <span><b>{p.nombre}</b>{c.etiqueta === 'dejar' && <Sello tipo="ok">mejor dejarlo</Sello>}<span className="sub-linea">{c.explica}</span></span></label>
        )
      })}</div>
      {pie(true, 'Seguir', () => setPaso(paso + 1))}
    </>)
    else if (actual === 'temporales') cuerpo = (<>
      {avance}{cabeza('¿Borro los archivos temporales?', 'Restos que dejan Windows y los programas, y descargas de actualizaciones ya instaladas. Esto no se puede deshacer, pero lo que haga falta se vuelve a crear.')}
      <div className="ahora"><span className="punto info" />Ahora mismo ocupan {tam(datos.temporales)}.</div>
      <div className="respuestas">
        {respuesta('si', ['Sí, bórralos', 'Libera espacio. Los navegadores y la papelera no se tocan.'], temporales === 'si', true, () => { setTemporales('si'); setPaso(paso + 1) })}
        {respuesta('no', ['No', 'Se quedan donde están.'], temporales === 'no', false, () => { setTemporales('no'); setPaso(paso + 1) })}
      </div>
      {pie(false, 'Saltar', () => { setTemporales(null); setPaso(paso + 1) })}
    </>)
    else {
      const q = actual, ojo = q.ojo?.(datos), suyos = datos.cambios.filter((c) => c.pregunta === q.id && c.estado !== 'nodisponible')
      const empezada = suyos.some((c) => c.estado === 'hecho')
      const contestar = (v: Respuesta | null) => { const { [q.id]: _, ...resto } = resp; setResp(v ? { ...resto, [q.id]: v } : resto); setPaso(paso + 1) }
      cuerpo = (<>
        {avance}{cabeza(q.titulo, q.texto)}
        <div className="ahora"><span className="punto info" />{empezada ? 'Ahora mismo una parte ya está hecha.' : q.ahora(datos)}</div>
        {ojo && <div className="aviso-banda">{ojo}</div>}
        <div className="respuestas">
          {respuesta('si', q.si, resp[q.id] === 'si', q.recomendado === true, () => contestar('si'))}
          {respuesta('no', q.no, resp[q.id] === 'no', false, () => contestar('no'))}
        </div>
        <details key={q.id} className="mas incluye"><summary>Ver qué incluye ({suyos.length})</summary><div className="lista-guiada">{suyos.map((c) => (
          <label key={c.id} className="fila-simple casilla"><input type="checkbox" disabled={c.estado === 'hecho'} checked={c.estado === 'hecho' || !excluidos.includes(c.id)} onChange={(e) => marcar(excluidos, setExcluidos, c.id, !e.target.checked)} />
            <span>{c.titulo}{c.estado === 'hecho' ? <Sello tipo="ok">ya está</Sello> : <Alcance pc={c.ambito === 'pc'} />}</span></label>
        ))}</div></details>
        {pie(false, 'Saltar', () => contestar(null))}
      </>)
    }
  } else cuerpo = (<>
    {cabeza(cuantos ? `Esto es lo que voy a cambiar (${cuantos})` : 'No hay nada que cambiar', cuantos ? 'Si quieres quitar algo, vuelve atrás y cambia la respuesta.' : 'Has dejado todo como está.')}
    {cuantos > 0 && <>
      <div className="lista-guiada">
        {elegidos.map((c) => <div key={c.id} className="fila-simple"><span>{c.titulo}</span><Alcance pc={c.ambito === 'pc'} /></div>)}
        {programasFuera.map((p) => <div key={p.id} className="fila-simple"><span>{p.nombre} deja de arrancar con Windows</span><Alcance pc={ambitoPrograma(p.id)} /></div>)}
        {borrar && <div className="fila-simple"><span>Borrar {tam(datos.temporales)} de temporales</span><Sello tipo="aviso">no se puede deshacer</Sello></div>}
      </div>
      <label className="casilla"><input type="checkbox" checked={punto} onChange={(e) => setPunto(e.target.checked)} /><span>Crear antes un punto de restauración<span className="sub-linea">Recomendado. Tarda un par de minutos.</span></span></label>
    </>}
    {aviso && <div className="aviso-banda" role="alert">{aviso}</div>}
    {ocupado && cuantos > 0 && <p className="guiada-nota">Hay otra tarea en marcha. Espera a que termine para aplicar.</p>}
    <div className="pie-pasos barra-accion"><button className="boton" onClick={() => setPaso(paso - 1)}>Atrás</button>
      {cuantos ? <button className="boton principal-b grande" disabled={ocupado || bloqueado || enviando} onClick={() => void aplicar()}>Aplicar los cambios</button> : <button className="boton principal-b" onClick={reiniciarGuia}>Terminar</button>}</div>
  </>)

  return <div ref={caja} className="pagina facil guiada" hidden={!visible}>{cuerpo}</div>
}
