import { useRef, useState } from 'react'
import { Confirmar, PageHeader, Sello, Vacio } from '../../../renderer/src/componentes/Basicos'
import { clasificar, type Etiqueta } from '../conocidos'

export interface ItemInicio { tipo: 'registro' | 'tarea' | 'tienda'; id: string; nombre: string; ambito: string; orden: string; activo: boolean; icono?: string }
export interface Arranque { segundos: number; escritorio: number; fecha: string; lentos: string[] }
type Filtro = 'todos' | 'activos' | 'apagados'
const SELLO: Record<Etiqueta, { tipo: 'ok' | 'aviso' | 'gris' | 'error'; texto: string }> = {
  quitar: { tipo: 'ok', texto: 'Se puede desactivar' }, opcional: { tipo: 'aviso', texto: 'Opcional' },
  desconocido: { tipo: 'gris', texto: 'Desconocido' }, dejar: { tipo: 'error', texto: 'Mejor dejarlo' }
}
const ORDEN: Etiqueta[] = ['quitar', 'opcional', 'desconocido', 'dejar']

export default function Inicio({ items, arranque, admin, ocupado, alRecargar, alCambiar, alDesactivar }: {
  items: ItemInicio[] | null; arranque: Arranque | null; admin: boolean; ocupado: boolean; alRecargar: () => void; alCambiar: (it: ItemInicio, activar: boolean) => void
  alDesactivar: (lista: ItemInicio[]) => void
}) {
  const [filtro, setFiltro] = useState<Filtro>('todos')
  const [pedido, setPedido] = useState<{ lista: ItemInicio[]; delicado: boolean } | null>(null)
  const lista = items ?? []
  const activos = lista.filter((i) => i.activo).length
  // Primero lo que se cargaba al leer la lista: se recuerda ese estado para que al apagar un interruptor la fila no salte de sitio
  const clave = (i: ItemInicio) => `${i.tipo}|${i.id}`
  const alLeer = useRef(new Map<string, boolean>())
  if (!lista.length) alLeer.current.clear()
  for (const i of lista) if (!alLeer.current.has(clave(i))) alLeer.current.set(clave(i), i.activo)
  const visibles = lista.filter((i) => filtro === 'todos' || (filtro === 'activos' ? i.activo : !i.activo))
    .map((i) => ({ i, c: clasificar(i.orden) }))
    .sort((a, b) => Number(alLeer.current.get(clave(b.i))) - Number(alLeer.current.get(clave(a.i))) || ORDEN.indexOf(a.c.etiqueta) - ORDEN.indexOf(b.c.etiqueta) || a.i.nombre.localeCompare(b.i.nombre, 'es'))
  // Lo de todos los usuarios y las tareas programadas piden administrador; si falta, el interruptor se bloquea con su motivo
  const necesitaAdmin = (i: ItemInicio) => i.tipo === 'tarea' || i.ambito.startsWith('Todos')
  const sobran = lista.filter((i) => i.activo && !(necesitaAdmin(i) && !admin) && clasificar(i.orden).etiqueta === 'quitar')
  const chip = (id: Filtro, texto: string, n: number) => <button className="chip" aria-pressed={filtro === id} onClick={() => setFiltro(id)}>{texto}<span className="cuenta num">{n}</span></button>

  return (
    <div className="pagina">
      <PageHeader titulo="Inicio de Windows" subtitulo="Lo que se carga al encender el equipo. Desactivar no desinstala nada y se puede volver a activar cuando quieras. En la duda, deja el antivirus y los drivers de audio y táctil."
        acciones={<button className="boton" disabled={ocupado} onClick={alRecargar}>Actualizar la lista</button>} />
      {arranque && (
        <div className="resumen-barra" role="status">
          <span className="grande num">{arranque.segundos} s</span>
          <span className="sub">el último arranque completo{arranque.escritorio > 0 ? `, con el escritorio listo a los ${arranque.escritorio} s` : ''} (medido por Windows el {arranque.fecha.split('-').reverse().join('/')}){arranque.lentos.length > 0 && <> · Según Windows lo ralentizaron: <b>{arranque.lentos.join(', ')}</b></>}</span>
        </div>
      )}
      <div className="filtros" role="group" aria-label="Qué ver">
        {chip('todos', 'Todos', lista.length)}{chip('activos', 'Se cargan', activos)}{chip('apagados', 'Desactivados', lista.length - activos)}
      </div>
      {items === null || (ocupado && !lista.length) ? <p className="vacio" role="status">Leyendo los programas de inicio…</p>
        : !visibles.length ? <Vacio>No hay nada en esta lista.</Vacio>
        : <section className="grupo" aria-label="Programas de inicio">
            {visibles.map(({ i, c }) => {
              const bloqueado = necesitaAdmin(i) && !admin
              return (
                <div key={`${i.tipo}|${i.id}`} className={`fila-i ${i.activo ? '' : 'apagada'}`}>
                  <div className="con-icono">
                    {i.icono ? <img className="icono-app" src={i.icono} alt="" /> : <span className="icono-app vacio-i" aria-hidden="true">{i.nombre.charAt(0).toUpperCase()}</span>}
                    <div>
                    <h3>{i.nombre}{i.tipo === 'tarea' && <span className="etiqueta info">Tarea programada</span>}</h3>
                    <div className="explica">{c.explica}</div>
                    {bloqueado && <div className="amb">Necesita administrador para cambiarlo</div>}
                    <details><summary>Detalle técnico</summary><div className="amb">{i.tipo === 'tarea' ? 'Se inicia con Windows' : i.ambito}</div>{i.orden && <div className="ruta">{i.orden}</div>}</details>
                    </div>
                  </div>
                  <div className="fila-fin">
                    <Sello tipo={SELLO[c.etiqueta].tipo}>{SELLO[c.etiqueta].texto}</Sello>
                    <label className="interruptor" title={i.activo ? 'Se carga al iniciar: pulsa para desactivarlo' : 'No se carga al iniciar: pulsa para activarlo'}>
                      <input type="checkbox" role="switch" checked={i.activo} disabled={ocupado || bloqueado} aria-label={`${i.nombre}: se carga al iniciar Windows`}
                        onChange={(e) => { if (!e.target.checked && c.etiqueta === 'dejar') setPedido({ lista: [i], delicado: true }); else alCambiar(i, e.target.checked) }} />
                      <span />
                    </label>
                  </div>
                </div>
              )
            })}
          </section>}
      {sobran.length > 0 && (
        <div className="barra-pie">
          <span role="status"><b className="num">{sobran.length}</b> {sobran.length === 1 ? 'se puede desactivar' : 'se pueden desactivar'} sin problema.</span>
          <button className="boton principal-b" disabled={ocupado} onClick={() => setPedido({ lista: sobran, delicado: false })}>{sobran.length === 1 ? 'Desactivar ese' : `Desactivar esos ${sobran.length}`}</button>
        </div>
      )}
      <Confirmar abierto={!!pedido} titulo={pedido?.delicado ? 'Mejor dejarlo activo' : 'Desactivar al iniciar Windows'}
        texto={pedido?.delicado ? `${pedido.lista[0].nombre}: ${clasificar(pedido.lista[0].orden).explica} ¿Desactivarlo de todos modos?` : `No se desinstala nada y se puede volver a activar. Se dejarán de cargar: ${pedido?.lista.map((i) => i.nombre).join(', ') ?? ''}.`}
        textoOk={pedido?.delicado ? 'Desactivar de todos modos' : 'Desactivar'} textoNo="Cancelar"
        alAceptar={() => { const p = pedido; setPedido(null); if (!p) return; if (p.delicado) alCambiar(p.lista[0], false); else alDesactivar(p.lista) }} alCancelar={() => setPedido(null)} />
    </div>
  )
}
