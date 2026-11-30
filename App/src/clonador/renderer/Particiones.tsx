import { useEffect, useRef, useState } from 'react'
import { PageHeader, Veredicto } from '../../renderer/src/componentes/Basicos'
import type { Fin, Mapa, DiscoMapa, Particion, Hueco, PedidoParticion, Plan, Operacion } from '../preload'
import BarraDisco, { SaludDisco, CLASE,nombreParticion, tam, type Eleccion } from './BarraDisco'

const limpiar = (e: unknown) => String(e).replace(/^Error: (Error invoking remote method '[^']+': )?(Error: )?/, '')
const TITULO: Record<Operacion, string> = { enlinea: 'Poner en línea', inicializar: 'Inicializar el disco', crear: 'Crear partición', formatear: 'Formatear', borrar: 'Borrar partición', letra: 'Cambiar la letra', activa: 'Marcar como activa', ampliar: 'Ampliar', encoger: 'Encoger', recuperacion: 'Apartar la recuperación', comprobar: 'Comprobar errores' }

type Formulario = { op: Operacion; gb: string; sistema: 'NTFS' | 'exFAT' | 'FAT32'; etiqueta: string; letra: string; estilo: 'GPT' | 'MBR'; tipo: string; forzar: boolean; sinHibernacion: boolean; sinPuntos: boolean }
const formulario = (op: Operacion): Formulario => ({ op, gb: '', sistema: 'NTFS', etiqueta: '', letra: '', estilo: 'GPT', tipo: '', forzar: false, sinHibernacion: false, sinPuntos: false })

/** Tipos que se pueden crear en un hueco (el primero es el normal) y qué es cada uno. */
function tiposDe(d: DiscoMapa, h: Hueco): { v: string; texto: string; nota?: string; no?: boolean }[] {
  if (d.estilo === 'GPT') return [
    { v: 'datos', texto: 'Datos (lo normal)' },
    { v: 'efi', texto: 'EFI (arranque)', nota: 'FAT32, sin letra y vacía. Hacen falta al menos 100 MB (260 MB en discos de sectores de 4 KB).' },
    { v: 'recuperacion', texto: 'Recuperación', nota: 'NTFS, sin letra y vacía. Hacen falta al menos 300 MB.' }
  ]
  if (h.logico) return [{ v: 'logica', texto: 'Unidad lógica', nota: 'Este hueco está dentro de la partición extendida.' }]
  const ya = d.particiones.some((x) => x.clase === 'extendida')
  return [
    { v: 'primaria', texto: 'Primaria (lo normal)' },
    { v: 'extendida', texto: ya ? 'Extendida (ya hay una)' : 'Extendida (para meter unidades lógicas)', no: ya, nota: 'No lleva formato ni letra. Dentro se crean después las unidades lógicas.' }
  ]
}

/** Qué se puede intentar con lo elegido y, si no, por qué. El motor vuelve a comprobarlo todo: esto es para no ofrecer lo imposible. */
function opciones(d: DiscoMapa, p: Particion | null, h: Hueco | null): { op: Operacion; no?: string }[] {
  if (d.sinConexion || d.soloLectura) return [{ op: 'enlinea' }]
  if (d.estilo === 'RAW') return [{ op: 'inicializar' }]
  if (d.dinamico) return p ? [{ op: 'letra', no: 'Disco dinámico: usa Administración de discos.' }] : []
  if (h) return [{ op: 'crear' }]
  if (!p) return []
  const fija = p.esWindows ? 'Aquí está el Windows en marcha.' : p.esArranque ? 'Sin ella el equipo no enciende.' : p.esKit ? 'Aquí está el kit.' : p.clase === 'extendida' ? 'Contiene otras particiones.' : ''
  const sinTam = p.sistema !== 'NTFS' || p.maximo === null ? 'Con Windows en marcha solo se cambia el tamaño de particiones NTFS.' : ''
  const lista: { op: Operacion; no?: string }[] = [
    { op: 'comprobar', no: p.letra && ['NTFS', 'FAT32', 'exFAT'].includes(p.sistema) ? undefined : 'Solo unidades con letra en NTFS, FAT32 o exFAT.' },
    { op: 'ampliar', no: sinTam || (p.maximo! - p.bytes < 1024 ** 2 ? 'No hay espacio sin asignar justo detrás.' : undefined) },
    { op: 'encoger', no: sinTam || undefined },
    { op: 'letra', no: fija || (p.clase === 'reservada' ? 'No puede tener letra.' : undefined) },
    { op: 'formatear', no: fija || undefined },
    { op: 'borrar', no: fija || undefined }
  ]
  if (d.estilo === 'MBR') lista.push({ op: 'activa', no: d.esWindows ? 'Es el disco con el que arranca este equipo.' : p.activa ? 'Ya es la activa.' : undefined })
  const detras = d.particiones.filter((x) => x.offset >= p.offset + p.bytes).sort((a, b) => a.offset - b.offset)[0]
  if (p.esWindows && d.estilo === 'GPT' && detras?.clase === 'recuperacion' && d.huecos.some((x) => x.offset >= detras.offset + detras.bytes && x.offset - (detras.offset + detras.bytes) < 8 * 1024 ** 2)) lista.unshift({ op: 'recuperacion' })
  return lista
}

export default function Particiones({ visible, alOcupar, ocupadoFuera }: { visible: boolean; alOcupar: (si: boolean) => void; ocupadoFuera: boolean }) {
  const [mapa, setMapa] = useState<Mapa | null>(null)
  const [elegido, setElegido] = useState<Eleccion | null>(null)
  const [form, setForm] = useState<Formulario | null>(null)
  const [plan, setPlan] = useState<Plan | null>(null)
  const [trabajo, setTrabajo] = useState<'' | 'mapa' | 'plan' | 'aplicar'>('')
  const [lineas, setLineas] = useState<string[]>([])
  const [frase, setFrase] = useState('')
  const [resultado, setResultado] = useState<{ tono: 'ok' | 'aviso' | 'error'; titulo: string; detalle: string } | null>(null)
  const [pidiendo, setPidiendo] = useState(false)
  const trabajoRef = useRef('')
  const pedido = useRef<PedidoParticion | null>(null)
  const dialogo = useRef<HTMLDialogElement>(null)
  const poner = (t: typeof trabajo) => { trabajoRef.current = t; setTrabajo(t); alOcupar(t !== '') }

  const leer = async () => {
    setPlan(null); setForm(null); setElegido(null); poner('mapa')
    // Si ni siquiera arranca, no llega «fin»: el mapa se deja vacío para que no se quede en «Leyendo los discos…»
    const fallo = (detalle: string) => { poner(''); setMapa((x) => x ?? { t: 'mapa', discos: [], letras: [] }); setResultado({ tono: 'error', titulo: 'No se pudieron leer los discos', detalle }) }
    try { const r = await window.clonador.particiones({ accion: 'mapa' }); if (!r.ok) fallo(r.mensaje) }
    catch (e) { fallo(limpiar(e)) }
  }
  useEffect(() => {
    const quitar = [
      window.clonador.alLinea((l) => { if (trabajoRef.current === 'plan' || trabajoRef.current === 'aplicar') setLineas((a) => [...a, l].slice(-500)) }),
      window.clonador.alParticiones((m) => {
        if (m.t === 'mapa') setMapa(m)
        if (m.t === 'plan') setPlan(m)
        if (m.t === 'error') setResultado({ tono: 'error', titulo: 'No se pudo', detalle: m.mensaje })
        if (m.t === 'fin') setResultado(m.ok ? (m.mensaje === 'Hecho.' ? { tono: 'ok', titulo: 'Hecho', detalle: pedido.current?.op === 'comprobar' ? 'No se han encontrado errores.' : 'Comprueba el mapa de arriba.' } : { tono: 'aviso', titulo: 'Hecho, con un aviso', detalle: m.mensaje }) : { tono: 'error', titulo: 'No se ha podido terminar', detalle: m.mensaje })
      }),
      window.clonador.alFin((f: Fin) => {
        if (!f.op.startsWith('particiones')) return
        const era = trabajoRef.current
        poner('')
        if (era === 'mapa' && f.codigo !== 0) setMapa((x) => x ?? { t: 'mapa', discos: [], letras: [] })
        if (era === 'aplicar') {
          // Si el motor se negó o se paró sin dar resultado, hay que decirlo: nunca puede parecer que se aplicó
          if (f.codigo !== 0) setResultado((r) => r ?? { tono: 'error', titulo: 'No se ha aplicado', detalle: 'Mira el registro y el mapa para ver cómo está el disco.' })
          setPlan(null); setForm(null); setElegido(null)
          void leerDespues()
        }
      })
    ]
    const leerDespues = async () => { poner('mapa'); try { const r = await window.clonador.particiones({ accion: 'mapa' }); if (!r.ok) poner('') } catch { poner('') } }
    return () => quitar.forEach((q) => q())
  }, [])
  // El mapa se lee la primera vez que se abre la pestaña
  useEffect(() => { if (visible && !mapa && !trabajoRef.current && !ocupadoFuera) void leer() }, [visible, ocupadoFuera])
  useEffect(() => {
    const el = dialogo.current
    if (!el) return
    if (pidiendo && !el.open) el.showModal()
    if (!pidiendo && el.open) el.close()
  }, [pidiendo])

  // Con varios discos el panel queda por debajo de la ventana: se trae a la vista lo último que ha salido
  useEffect(() => { if (visible) (document.querySelector('.plan') ?? document.querySelector('.res-part') ?? document.querySelector('.panel-particion'))?.scrollIntoView({ block: 'nearest' }) }, [elegido, form?.op, plan, resultado])

  const d = mapa?.discos.find((x) => x.numero === elegido?.disco) ?? null
  const p = d && elegido && !elegido.hueco ? d.particiones.find((x) => x.offset === elegido.offset) ?? null : null
  const h = d && elegido?.hueco ? d.huecos.find((x) => x.offset === elegido.offset) ?? null : null
  const ocupado = trabajo !== '' || ocupadoFuera
  const elegir = (e: Eleccion) => { setElegido(e); setForm(null); setPlan(null); setResultado(null); setLineas([]) }
  const cambiar = (c: Partial<Formulario>) => { setForm((f) => (f ? { ...f, ...c } : f)); setPlan(null) }   // cambiar algo anula el plan visto

  const verPlan = async () => {
    if (!d || !form) return
    const gb = Number(form.gb.replace(',', '.'))
    // Un tamaño mal escrito no puede acabar siendo «todo el hueco»
    if (form.gb.trim() && !(gb > 0)) { setResultado({ tono: 'error', titulo: 'Tamaño no válido', detalle: 'Escribe solo el número de GB, por ejemplo 80 o 80,5.' }); return }
    const tipo = form.op === 'crear' && h ? form.tipo || tiposDe(d, h)[0].v : ''
    const especial = ['efi', 'recuperacion', 'extendida'].includes(tipo)   // sin formato a elegir, etiqueta ni letra
    const q: PedidoParticion = { tipo, op: form.op, disco: d.numero, discoId: d.id, offset: p?.offset ?? h?.offset ?? 0, bytes: form.gb.trim() ? Math.round(gb * 1024 ** 3) : 0, sistema: especial ? 'NTFS' : form.sistema, etiqueta: especial ? '' : form.etiqueta, letra: !especial && (form.op === 'letra' || form.op === 'crear') ? form.letra : '', estilo: form.estilo, forzar: form.forzar, sinHibernacion: form.sinHibernacion && bajoMinimo, sinPuntos: form.sinPuntos && bajoMinimo }
    pedido.current = q
    setPlan(null); setResultado(null); setLineas([]); poner('plan')
    try { const r = await window.clonador.particiones({ accion: 'plan', pedido: q }); if (!r.ok) { poner(''); setResultado({ tono: 'error', titulo: 'No se pudo preparar el plan', detalle: r.mensaje }) } }
    catch (e) { poner(''); setResultado({ tono: 'error', titulo: 'No se pudo preparar el plan', detalle: limpiar(e) }) }
  }
  const aplicar = async () => {
    if (!pedido.current || !plan) return
    setPidiendo(false); setResultado(null); setLineas([]); poner('aplicar')
    try { const r = await window.clonador.particiones({ accion: 'aplicar', pedido: pedido.current, confirmo: plan.escribir ? frase : plan.frase }); if (!r.ok) { poner(''); setResultado({ tono: 'error', titulo: 'No se pudo empezar', detalle: r.mensaje }) } }
    catch (e) { poner(''); setResultado({ tono: 'error', titulo: 'No se pudo empezar', detalle: limpiar(e) }) }
  }

  const protegida = p && !['datos'].includes(p.clase)
  const pedidoBytes = Math.round(Number((form?.gb ?? '').replace(',', '.')) * 1024 ** 3)
  // Las ayudas para encoger solo se ofrecen cuando se pide bajar de lo que Windows permite ahora
  const bajoMinimo = !!p && (p.minimo === null || (pedidoBytes > 0 && pedidoBytes < p.minimo))
  const campoTam = (texto: string, pista: string) => <label className="campo">{texto}<input inputMode="decimal" value={form?.gb ?? ''} placeholder={pista} onChange={(e) => cambiar({ gb: e.target.value })} disabled={ocupado} /></label>
  const campoLetra = (vacia: string) => <label className="campo">Letra<select value={form?.letra ?? ''} onChange={(e) => cambiar({ letra: e.target.value })} disabled={ocupado}><option value="">{vacia}</option>{mapa?.letras.map((x) => <option key={x} value={x}>{x}:</option>)}</select></label>
  const campoFormato = <><label className="campo">Sistema de archivos<select value={form?.sistema ?? 'NTFS'} onChange={(e) => cambiar({ sistema: e.target.value as Formulario['sistema'] })} disabled={ocupado}><option>NTFS</option><option>exFAT</option><option>FAT32</option></select></label>
    <label className="campo">Etiqueta<input value={form?.etiqueta ?? ''} maxLength={32} onChange={(e) => cambiar({ etiqueta: e.target.value })} disabled={ocupado} /></label></>
  const tipos = d && h ? tiposDe(d, h) : []
  const elTipo = tipos.find((x) => x.v === form?.tipo) ?? tipos[0]
  const casilla = (clave: 'forzar' | 'sinHibernacion' | 'sinPuntos', texto: string) => <label className="casilla"><input type="checkbox" checked={form?.[clave] ?? false} onChange={(e) => cambiar({ [clave]: e.target.checked })} disabled={ocupado} /><span>{texto}</span></label>

  return (
    <div className="pagina" hidden={!visible}>
      <PageHeader titulo="Particiones" subtitulo="Elige un trozo del mapa y qué hacer con él. Primero ves el plan; nada cambia hasta que lo aplicas. Casi nada de esto se puede deshacer: copia antes lo que importe." acciones={<button className="boton" disabled={ocupado} onClick={() => void leer()}>Volver a leer los discos</button>} />
      {!mapa && <p className="vacio" role="status">{ocupadoFuera ? 'Hay otra operación en marcha: el mapa se lee cuando termine.' : 'Leyendo los discos…'}</p>}
      {mapa?.discos.map((x) => (
        <section key={x.id || x.numero} className="disco" aria-label={`Disco ${x.numero}`}>
          <h2>Disco {x.numero} · {x.nombre} <span>{tam(x.bytes)} · {x.estilo === 'RAW' ? 'sin inicializar' : x.estilo} · {x.bus}{x.esWindows ? ' · Windows en marcha' : ''}{x.esKit ? ' · este kit' : ''}{x.sinConexion ? ' · sin conexión' : ''}{x.soloLectura ? ' · solo lectura' : ''}{x.salud && x.salud !== 'Healthy' ? ` · salud: ${x.salud}` : ''}</span></h2>
          <SaludDisco disco={x} />
          <BarraDisco disco={x} elegido={elegido} ocupado={ocupado} alElegir={elegir} />
        </section>
      ))}

      {d && elegido && (
        <section className="bloque panel-particion" aria-label="Lo elegido">
          <h2>{p ? `${nombreParticion(p)} · partición ${p.numero}` : h ? 'Espacio sin asignar' : 'Disco entero'} del disco {d.numero} · {d.nombre}</h2>
          {p && <p className="nota-vacia">{[CLASE[p.clase], p.logica ? 'unidad lógica' : d.estilo === 'MBR' ? 'primaria' : '', p.sistema, tam(p.bytes), p.libre !== null ? `${tam(p.libre)} libres` : '', p.activa ? 'activa' : '', p.minimo !== null && p.maximo !== null ? `Windows permite dejarla entre ${tam(p.minimo)} y ${tam(p.maximo)}` : ''].filter(Boolean).join(' · ')}</p>}
          {h && <p className="nota-vacia">{tam(h.bytes)} sin usar{h.logico ? ' dentro de la partición extendida' : ''}.</p>}
          <div className="ops">
            {opciones(d, p, h).map((o) => <button key={o.op} className="boton" aria-pressed={form?.op === o.op} disabled={ocupado || !!o.no} title={o.no} onClick={() => { setForm(formulario(o.op)); setPlan(null); setResultado(null); setLineas([]) }}>{TITULO[o.op]}</button>)}
          </div>
          {p && [...new Set(opciones(d, p, null).flatMap((o) => o.no ?? []))].map((x) => <p key={x} className="nota-vacia"><b>{opciones(d, p, null).filter((o) => o.no === x).map((o) => TITULO[o.op]).join(', ')}:</b> {x}</p>)}
          {form && (
            <div className="formulario">
              {form.op === 'inicializar' && <label className="campo">Tipo de tabla<select value={form.estilo} onChange={(e) => cambiar({ estilo: e.target.value as 'GPT' | 'MBR' })} disabled={ocupado}><option value="GPT">GPT (lo normal hoy)</option><option value="MBR">MBR (equipos antiguos)</option></select></label>}
              {form.op === 'crear' && h && elTipo && <>
                <label className="campo">Tipo de partición<select value={elTipo.v} onChange={(e) => cambiar({ tipo: e.target.value })} disabled={ocupado || tipos.length < 2}>{tipos.map((x) => <option key={x.v} value={x.v} disabled={x.no}>{x.texto}</option>)}</select></label>
                {campoTam('Tamaño en GB', `Vacío = todo (${tam(h.bytes)})`)}
                {!['efi', 'recuperacion', 'extendida'].includes(elTipo.v) && <>{campoFormato}{campoLetra('La primera libre')}</>}
                {elTipo.nota && <p className="nota-vacia nota-tipo">{elTipo.nota}</p>}
              </>}
              {form.op === 'formatear' && campoFormato}
              {form.op === 'ampliar' && p && campoTam('Tamaño nuevo en GB', `Vacío = el máximo (${tam(p.maximo ?? p.bytes)})`)}
              {form.op === 'encoger' && p && <>{campoTam('Tamaño nuevo en GB', p.minimo !== null ? `Mínimo ahora: ${tam(p.minimo)}` : '')}
                {bajoMinimo && p.esWindows && casilla('sinHibernacion', 'Windows no deja bajar tanto: quitar la hibernación mientras dura (se vuelve a activar).')}
                {bajoMinimo && !!p.letra && casilla('sinPuntos', 'Windows no deja bajar tanto: borrar los puntos de restauración de esta unidad. No se recuperan.')}</>}
              {form.op === 'letra' && campoLetra(p?.letra ? 'Quitar la letra' : 'Elige una letra')}
              {(form.op === 'formatear' || form.op === 'borrar') && protegida && casilla('forzar', 'Sé lo que es: es una partición protegida y quiero continuar.')}
              <div className="fila-acciones"><button className="boton principal-b" disabled={ocupado} onClick={() => void verPlan()}>{trabajo === 'plan' ? 'Preparando el plan…' : 'Ver el plan'}</button></div>
            </div>
          )}
          {plan && (
            <div className="plan" role="status">
              {plan.bloqueos.length > 0 ? <Veredicto tono="error" titulo="No se puede hacer así">{plan.bloqueos.join(' ')}</Veredicto> : <>
                <h3>Esto es lo que se hará</h3>
                <ol>{plan.pasos.map((x) => <li key={x}>{x}</li>)}</ol>
                {plan.avisos.map((x) => <p key={x} className="aviso-txt">{x}</p>)}
                <div className="fila-acciones"><button className={`boton ${plan.escribir ? 'peligro-b' : 'principal-b'}`} disabled={ocupado} onClick={() => { setFrase(''); setPidiendo(true) }}>Aplicar…</button></div>
              </>}
            </div>
          )}
        </section>
      )}
      {trabajo === 'aplicar' && <p className="aviso-txt" role="status">Aplicando. No apagues el equipo ni quites discos.</p>}
      {resultado && <div className="res-part"><Veredicto tono={resultado.tono} titulo={resultado.titulo}>{resultado.detalle}</Veredicto></div>}
      {!plan && lineas.length > 0 && <section className="bloque" aria-label="Registro de particiones"><h2>Registro</h2><div className="consola clon" role="log" tabIndex={0}>{lineas.join('\n')}</div></section>}
      <p className="nota-vacia">Con Windows encendido no se puede mover el inicio de una partición ni cambiar el tamaño de las que no son NTFS. Para eso, arranca el equipo con GParted Live (gparted.org).</p>

      <dialog ref={dialogo} className="frase" onCancel={(e) => { e.preventDefault(); setPidiendo(false) }} aria-labelledby="dlg-part">
        <h2 id="dlg-part">{plan ? [TITULO[plan.op], d && `Disco ${d.numero}`, p ? `${nombreParticion(p)} (${tam(p.bytes)})` : h && `Hueco de ${tam(h.bytes)}`].filter(Boolean).join(' · ') : ''}</h2>
        <ol>{plan?.pasos.map((x) => <li key={x}>{x}</li>)}</ol>
        {plan?.escribir ? <>
          <p>No se puede deshacer. Para continuar escribe exactamente: <code>{plan.frase}</code></p>
          <input value={frase} onChange={(e) => setFrase(e.target.value)} aria-label="Frase de confirmación" autoComplete="off" spellCheck={false} />
        </> : <p>Comprueba que es el disco que quieres.</p>}
        <div className="pie-dialogo">
          <button className="boton" autoFocus onClick={() => setPidiendo(false)}>Cancelar</button>
          <button className={`boton ${plan?.escribir ? 'peligro-b' : 'principal-b'}`} disabled={!plan || (plan.escribir && frase !== plan.frase)} onClick={() => void aplicar()}>Aplicar</button>
        </div>
      </dialog>
    </div>
  )
}
