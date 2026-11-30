import { useEffect, useState } from 'react'
import { ChevronRight } from 'lucide-react'
import { Medidor, PageHeader } from './Basicos'
import { UMBRAL_DISCO, UMBRAL_USO, tono } from './PanelRendimiento'
import { revisiones } from '../paginas/Inicio'
import { diasEncendido, leerResumen, numero, resumenCaducado, resumenGuardado } from '../equipo'
import { usaEjecutor, verbo, type Elemento, type Resumen, type Vivo } from '../tipos'

const LARGO = 2 * Math.PI * 62 * 0.75   // arco de 270°, abierto por abajo

function Arco({ nombre, pct, detalle, umbral = UMBRAL_USO }: { nombre: string; pct: number | null; detalle: string; umbral?: readonly [number, number] }) {
  const p = pct === null ? 0 : Math.max(0, Math.min(100, pct))
  return (
    <div className={`arco ${pct === null ? '' : tono(p, umbral) ?? ''}`}>
      <svg viewBox="0 0 160 150" role="meter" aria-label={nombre} aria-valuenow={pct === null ? undefined : Math.round(p)} aria-valuemin={0} aria-valuemax={100}>
        <circle className="pista" cx="80" cy="80" r="62" strokeDasharray={`${LARGO} 999`} transform="rotate(135 80 80)" />
        {p > 0 && <circle className="valor" cx="80" cy="80" r="62" strokeDasharray={`${(LARGO * p) / 100} 999`} transform="rotate(135 80 80)" />}
        <text x="80" y="90" className="num">{pct === null ? '–' : Math.round(p)}{pct !== null && <tspan> %</tspan>}</text>
      </svg>
      <b>{nombre}</b><span className="num">{detalle}</span>
    </div>
  )
}

/** Cabecera de la portada técnica: cómo está el equipo ahora, qué haría y por dónde seguir. Solo lee; cada botón abre lo que ya existe. */
export default function Portada({ elementos, ocupado, alLanzar, alDiagnostico, alReiniciar, alLimpiar, alArreglar, alNuevo, alEntrega }: {
  elementos: Elemento[]; ocupado: boolean; alLanzar: (e: Elemento) => void; alDiagnostico: () => void; alReiniciar: () => void
  alLimpiar: () => void; alArreglar: () => void; alNuevo: () => void; alEntrega: () => void
}) {
  const [r, setR] = useState<Resumen | null>(resumenGuardado())
  const [v, setV] = useState<Vivo | null>(null)
  const [fallo, setFallo] = useState(false)
  const [diagnostico, setDiagnostico] = useState<number | null>(null)
  const [pasos, setPasos] = useState(0)
  useEffect(() => { if (resumenCaducado()) leerResumen().then(setR).catch(() => setFallo(true)) }, [])
  // Si una lectura falla, se queda el dato anterior (o el hueco)
  useEffect(() => { window.kit.ultimoDiagnostico().then(setDiagnostico).catch(() => {}) }, [ocupado])   // al terminar uno, se vuelve a leer
  useEffect(() => { window.kit.equipoNuevo().then((m) => setPasos(Object.values(m).filter((x) => x.estado === 'hecho').length)).catch(() => {}) }, [ocupado])
  useEffect(() => {
    const t = () => window.kit.vivo().then(setV).catch(() => {})
    void t()
    const id = setInterval(t, 2000)
    return () => clearInterval(id)
  }, [])

  const lista = r ? revisiones(r, v) : []
  const pendientes = lista.filter((x) => x.tono !== 'ok')
  const dias = r ? diasEncendido(r) : NaN
  const sis = r?.volumenes.filter((x) => x.totalGb > 0).sort((a, b) => (a.letra.toUpperCase() === 'C' ? -1 : b.letra.toUpperCase() === 'C' ? 1 : a.letra.localeCompare(b.letra)))[0]
  const discosMal = r?.discos.filter((d) => d.salud !== 'Healthy').length ?? 0
  const gpu = v?.gpu ?? null
  const titulo = !r ? (fallo ? 'No se pudo leer el equipo' : 'Leyendo el equipo…') : pendientes.length ? `${pendientes.length === 1 ? 'Hay una cosa' : `Hay ${pendientes.length} cosas`} que mirar` : 'Sin avisos en la revisión rápida'
  const dato = (nombre: string, valor: string, clase = '') => <div className="caja-vidrio dato"><span>{nombre}</span><b className={clase}>{valor}</b></div>

  return (
    <>
      <PageHeader titulo={titulo} subtitulo={r ? [r.equipo, r.windows.replace(/^Microsoft\s+/, '')].filter(Boolean).join(' · ') : undefined}
        acciones={<button className="boton principal-b grande" disabled={ocupado} onClick={alDiagnostico}>Diagnóstico rápido</button>} />
      <section className="caja-vidrio arcos" aria-label="Uso del equipo ahora">
        <Arco nombre="Procesador" pct={v ? v.cpu : null} detalle={v?.cpuTemp != null ? `${v.cpuTemp} °C` : r ? `${r.nucleos} núcleos` : ''} />
        <Arco nombre="Memoria" pct={v && v.ramGb > 0 ? (v.ramUsadaGb / v.ramGb) * 100 : null} detalle={v ? `${numero(v.ramUsadaGb)} de ${numero(v.ramGb)} GB` : ''} />
        <Arco nombre="Gráfica" pct={gpu ? gpu.uso : null} detalle={gpu ? (gpu.temp !== null ? `${gpu.temp} °C` : 'En marcha') : 'Solo con NVIDIA'} />
        <Arco nombre={sis ? `Disco ${sis.letra}: ocupado` : 'Disco'} pct={sis ? ((sis.totalGb - sis.libreGb) / sis.totalGb) * 100 : null} detalle={sis ? `${numero(sis.libreGb, 0)} GB libres` : ''} umbral={UMBRAL_DISCO} />
      </section>
      {!!v?.hilos?.length && (
        <details className="caja-vidrio hilos">
          <summary>Carga por hilo del procesador</summary>
          <div>{v.hilos.map((h, i) => <div key={i}><span className="num">Hilo {i} · {h} %</span><Medidor valor={h} etiqueta={`Hilo ${i}`} /></div>)}</div>
        </details>
      )}
      <div className="datos-portada">
        {dato('Estado general', !r ? '–' : pendientes.length ? `${pendientes.length} ${pendientes.length === 1 ? 'aviso' : 'avisos'}` : 'Sin avisos', !r ? '' : pendientes.length ? 'aviso-txt' : 'bien')}
        {dato('Último diagnóstico', diagnostico ? new Date(diagnostico).toLocaleDateString('es-ES') : 'Ninguno todavía')}
        {dato('Encendido hace', !Number.isFinite(dias) ? '–' : dias < 1 ? `${Math.max(1, Math.round(dias * 24))} h` : `${numero(dias)} días`)}
        {dato('Discos', !r ? '–' : discosMal ? `${discosMal} con aviso` : 'Sin avisos', !r ? '' : discosMal ? 'aviso-txt' : 'bien')}
      </div>
      {pendientes.length > 0 && (
        <section className="caja-vidrio bloque" aria-label="Qué haría ahora">
          <h2>Qué haría ahora</h2>
          {pendientes.map((x) => {
            const e = elementos.find((y) => y.id === x.accion && y.soportado && y.disponible)
            return (
              <div className="revision" key={x.titulo}>
                <span className={`punto ${x.tono}`} role="img" aria-label={x.tono === 'aviso' ? 'Aviso' : 'Problema'} />
                <div><b>{x.titulo}</b><div className="det">{x.detalle}</div></div>
                {x.accion === 'reiniciar' ? <button className="boton" disabled={ocupado} onClick={alReiniciar}>Reiniciar</button>
                  : e && <button className="boton" disabled={ocupado && usaEjecutor(e)} onClick={() => alLanzar(e)} aria-label={`${verbo(e)} ${e.titulo}`}>{e.titulo}</button>}
              </div>
            )
          })}
        </section>
      )}
      <div className="atajos">
        {([['Limpiar', 'Temporales y programas', alLimpiar], ['Arreglar un fallo', 'Elige el síntoma', alArreglar], ['Equipo nuevo', pasos ? `${pasos} ${pasos === 1 ? 'paso hecho' : 'pasos hechos'}` : 'Recién instalado', alNuevo], ['Informe', 'Para entregar el equipo', alEntrega]] as const).map(([nombre, texto, ir]) => (
          <button className="caja-vidrio atajo" key={nombre} disabled={ocupado && nombre === 'Informe'} onClick={ir}><b>{nombre}</b><span>{texto}</span><ChevronRight size={18} strokeWidth={1.75} aria-hidden="true" /></button>
        ))}
      </div>
    </>
  )
}
