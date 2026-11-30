import { useEffect, useState } from 'react'
import { Medidor, PageHeader, Sello } from '../componentes/Basicos'
import type { Elemento } from '../tipos'
import type { Marcas } from '../../../main/equipoNuevo'

// El orden de aquí es el que se enseña. Los ids son los de PASOS (main/equipoNuevo.ts).
const PASOS = [
  { id: 'Actualizar_Windows.ps1', titulo: 'Actualizar Windows', texto: 'Parches y drivers de Windows Update. Puede pedir reinicio.', boton: 'Actualizar Windows' },
  { id: 'Reparar_Drivers_OEM.ps1', titulo: 'Drivers del fabricante', texto: 'Vídeo, red y chipset de HP y Lenovo. En otras marcas abre su programa oficial y el paso no se marca solo.', boton: 'Revisar drivers' },
  { id: 'Instalador_Basico.ps1', titulo: 'Instalar los programas básicos', texto: 'Navegador, compresor, PDF y vídeo. Tú marcas cuáles.', boton: 'Instalar' },
  { id: 'Actualizar_Software.ps1', titulo: 'Actualizar programas', texto: 'Pone al día lo que ya esté instalado.', boton: 'Actualizar programas' },
  { id: 'Desinstalar_Bloatware_Win11.ps1', titulo: 'Quitar lo que no se usa', texto: 'Aplicaciones que vienen con Windows. Tú marcas cuáles.', boton: 'Elegir' },
  { id: 'Activar_Seguridad_Windows.ps1', titulo: 'Activar la seguridad de Windows', texto: 'Antivirus de Windows y firewall encendidos y al día.', boton: 'Activar' },
  { id: 'Informe_Entrega.ps1', titulo: 'Informe de entrega', texto: 'Una página para el cliente con lo que se ha hecho.', boton: 'Crear informe' }
]

/** Lista de puesta en marcha de un equipo recién instalado. Cada paso lanza la herramienta de siempre; el proceso principal lo marca cuando termina bien. */
export default function EquipoNuevo({ elementos, ocupado, alLanzar, alInforme, alDiagnostico, alPedir }: {
  elementos: Elemento[]; ocupado: boolean; alLanzar: (e: Elemento) => void; alInforme: () => void; alDiagnostico: () => void
  alPedir: (d: { titulo: string; texto: string; ok: string; no?: string; alAceptar: () => void }) => void
}) {
  const [marcas, setMarcas] = useState<Marcas>({})
  useEffect(() => { void window.kit.equipoNuevo().then(setMarcas) }, [ocupado])   // al volver y al terminar algo
  const pasos = PASOS.flatMap((p) => { const e = elementos.find((x) => x.id === p.id && x.soportado && x.disponible); return e ? [{ ...p, e }] : [] })
  const hechos = pasos.filter((p) => marcas[p.id]?.estado === 'hecho').length
  const saltados = pasos.filter((p) => marcas[p.id]?.estado === 'saltado').length
  const toca = pasos.find((p) => !marcas[p.id])?.id

  return (
    <div className="pagina">
      <PageHeader titulo="Equipo recién instalado" subtitulo={`${pasos.length} pasos en orden. Se guarda lo hecho en este equipo, así puedes reiniciar y seguir. El informe de entrega compara con el diagnóstico de llegada.`}
        acciones={<>
          {hechos + saltados > 0 && <button className="boton" disabled={ocupado} onClick={() => alPedir({ titulo: 'Empezar de cero', texto: 'Se borran las marcas de estos pasos en este equipo. Lo que ya se instaló o cambió se queda como está.', ok: 'Borrar las marcas', no: 'Cancelar', alAceptar: () => void window.kit.equipoNuevoReiniciar().then(setMarcas) })}>Empezar de cero</button>}
          <button className="boton" disabled={ocupado} onClick={alDiagnostico}>Diagnóstico de llegada</button>
        </>} />
      <div role="status">
        <b>{hechos} de {pasos.length} pasos hechos</b>{saltados > 0 && ` · ${saltados} ${saltados === 1 ? 'saltado' : 'saltados'}`}
        <Medidor valor={hechos} max={pasos.length || 1} etiqueta="Pasos hechos" />
      </div>
      <section className="bloque" aria-label="Pasos">
        {pasos.map((p, i) => {
          const m = marcas[p.id]
          const lanzar = () => (p.id === 'Informe_Entrega.ps1' ? alInforme() : alLanzar(p.e))
          return (
            <div className={`paso ${m?.estado ?? (p.id === toca ? 'toca' : '')}`} key={p.id}>
              <span className="n num" aria-hidden="true">{i + 1}</span>
              <div><h3>{p.titulo}</h3><p>{p.texto}</p></div>
              <div className="paso-fin">
                {m?.estado === 'hecho' && <Sello tipo="ok">Hecho el {new Date(m.fecha).toLocaleDateString('es-ES')}</Sello>}
                {m?.estado === 'saltado' && <Sello tipo="gris">Saltado</Sello>}
                {!m && <button className="enlace" aria-label={`Saltar: ${p.titulo}`} onClick={() => void window.kit.equipoNuevoSaltar(p.id).then(setMarcas)}>Saltar</button>}
                <button className={`boton ${p.id === toca ? 'principal-b' : ''}`} disabled={ocupado} aria-label={`${m?.estado === 'hecho' ? 'Repetir' : p.boton}: ${p.titulo}`} onClick={lanzar}>{m?.estado === 'hecho' ? 'Repetir' : p.boton}</button>
              </div>
            </div>
          )
        })}
      </section>
    </div>
  )
}
