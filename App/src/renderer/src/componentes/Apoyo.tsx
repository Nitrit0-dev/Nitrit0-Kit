import { Heart } from 'lucide-react'

export function BotonApoyo({ alPulsar, clase = 'boton' }: { alPulsar: () => void; clase?: string }) {
  return <button type="button" className={clase} onClick={alPulsar}><Heart size={16} strokeWidth={1.75} aria-hidden="true" />Apoyar el proyecto</button>
}

/** Una línea discreta que solo sale cuando algo ha terminado bien. */
export function NotaApoyo({ alPulsar }: { alPulsar: () => void }) {
  return <p className="calma nota-apoyo">Gratis, sin anuncios ni telemetría. Si te ha sido útil, puedes <button type="button" className="enlace" onClick={alPulsar}>apoyar el proyecto en PayPal</button>.</p>
}
