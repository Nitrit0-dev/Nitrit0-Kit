// Piezas de la pantalla «Clonar disco». Solo pintan: qué se puede borrar y qué se hace lo deciden App y el motor.
import { useEffect, useRef } from 'react'
import type { Disco, DiscoMapa, PlanClon } from '../preload'
import BarraDisco, { SaludDisco, tam } from './BarraDisco'

export function Pasos({ actual, hecho }: { actual: number; hecho: boolean }) {
  return (
    <ol className="pasos-twin" aria-label="Pasos del clonado">
      {['Discos', 'Opciones', 'Revisar', 'Clonar'].map((nombre, i) => {
        const n = i + 1, ya = n < actual || (n === actual && hecho)
        return <li key={nombre} className={`paso${ya ? ' hecho' : n === actual ? ' toca' : ''}`} aria-current={n === actual ? 'step' : undefined}><span className="n" aria-hidden="true">{ya ? '✓' : n}</span><span>{nombre}{ya && <span className="solo-lector"> (hecho)</span>}</span></li>
      })}
    </ol>
  )
}

const detalle = (x: Disco) => [`${x.GB} GB`, x.Bus, x.Estilo, x.Serie ? `serie …${x.Serie.slice(-8)}` : 'sin serie', x.Letras ? `${x.Letras}:` : ''].filter(Boolean).join(' · ')

/** Origen o destino: vacía ofrece los discos; con uno elegido enseña sus datos y su mapa. */
export function TarjetaDisco({ rol, discos, elegido, mapa, activo, otro, alElegir }: {
  rol: 'origen' | 'destino'; discos: Disco[] | null; elegido: Disco | null; mapa: DiscoMapa | null; activo: boolean; otro: number | null; alElegir: (numero: string) => void
}) {
  const esDestino = rol === 'destino'
  // El destino nunca ofrece un disco bloqueado (Sistema o Kit); el motivo es solo el texto que lo explica
  const porQueNo = (x: Disco) => (esDestino && (x.Sistema || x.Kit) ? `🔒 ${x.Motivo || 'no se puede borrar'}` : x.Numero === otro ? (esDestino ? 'es el origen' : 'es el destino') : !esDestino && !x.TieneWindows ? 'sin Windows' : '')
  const conLibre = mapa?.particiones.filter((p) => p.libre !== null) ?? []
  const usado = conLibre.reduce((s, p) => s + p.bytes - (p.libre ?? 0), 0)
  return (
    <section className={`caja-disco ${rol}`} aria-label={esDestino ? 'Disco destino' : 'Disco origen'}>
      <h3>{esDestino ? 'Destino · se borra entero' : 'Origen · no se modifica'}</h3>
      {elegido ? <>
        <p className="nombre">Disco {elegido.Numero} · {elegido.Nombre}</p>
        <p className="datos">{detalle(elegido)}</p>
        <ul className="etiquetas">
          {elegido.TieneWindows && <li>Tiene Windows</li>}
          {elegido.Motivo && <li>{elegido.Motivo}</li>}
          {elegido.USB && <li>USB</li>}
          {conLibre.length > 0 && <li>Ocupado en sus unidades: {tam(usado)}</li>}
        </ul>
        {mapa && <SaludDisco disco={mapa} />}
        {mapa && <BarraDisco disco={mapa} />}
        <button className="boton" autoFocus disabled={!activo} onClick={() => alElegir('')}>Cambiar de disco</button>
      </> : !discos?.length ? <p className="nota-vacia" role="status">{discos ? 'No se han podido leer los discos.' : 'Leyendo discos…'}</p> : (
        <ul className="elegir">
          {discos.map((x) => {
            const no = porQueNo(x)
            return <li key={x.Numero}><button disabled={!activo || !!no} onClick={() => alElegir(String(x.Numero))}><b>Disco {x.Numero} · {x.Nombre}</b><span>{detalle(x)}</span><em>{no || 'Elegir'}</em></button></li>
          })}
        </ul>
      )}
    </section>
  )
}

const TIPO: Record<PlanClon['items'][number]['tipo'], [string, string]> = { ESP: ['Arranque (EFI)', 'arranque'], MSR: ['Reservada de Windows', 'reservada'], Windows: ['Windows', 'windows'], Recovery: ['Recuperación', 'recuperacion'], Datos: ['Datos', 'datos'] }

/** Cómo quedará el disco nuevo, según el plan que ha calculado el motor. */
export function PlanDibujado({ plan }: { plan: PlanClon }) {
  const total = plan.items.reduce((s, x) => s + x.bytes, 0) || 1
  const nombre = (x: PlanClon['items'][number]) => `${TIPO[x.tipo][0]}${x.letra ? ` (hoy ${x.letra}:)` : ''}${x.tipo === 'Datos' && x.etiqueta ? ` · ${x.etiqueta}` : ''}`
  return (
    <section className="bloque" aria-label="Así quedará el disco nuevo">
      <h2>Así quedará el disco nuevo</h2>
      <div className="barra-disco fija" aria-hidden="true">{plan.items.map((x, i) => <div key={i} className={`trozo ${TIPO[x.tipo][1]}`} style={{ flexGrow: Math.max(Math.sqrt(x.bytes / total), 0.06) }}><b>{TIPO[x.tipo][0]}</b><span>{tam(x.bytes)}</span></div>)}</div>
      <ul className="lista-plan">{plan.items.map((x, i) => <li key={i}>{nombre(x)}: <b>{tam(x.bytes)}</b>{Math.abs(x.bytes - x.antes) >= 1024 ** 2 ? ` (antes ${tam(x.antes)})` : ''}</li>)}</ul>
      <p className="nota-vacia">Windows ocupa {tam(plan.usado)}. Imagen temporal en {plan.carpeta || '(sin elegir)'}.</p>
    </section>
  )
}

/** El texto completo del motor, plegado: se abre solo si algo falla. */
export function Registro({ lineas, abierto, alAbrir, alGuardar }: { lineas: string[]; abierto: boolean; alAbrir: (si: boolean) => void; alGuardar: () => void }) {
  const consola = useRef<HTMLDivElement>(null)
  useEffect(() => { consola.current?.scrollTo({ top: consola.current.scrollHeight }) }, [lineas, abierto])
  return (
    <details className="mas registro" open={abierto} onToggle={(e) => alAbrir(e.currentTarget.open)}>
      <summary>Ver registro</summary>
      <div className="consola clon" ref={consola} role="log" aria-live="polite" tabIndex={0}>{lineas.length ? lineas.join('\n') : 'Aquí aparece el plan y el avance.'}</div>
      <div className="fila-acciones"><button className="boton" disabled={!lineas.length} onClick={alGuardar}>Guardar registro…</button></div>
    </details>
  )
}
