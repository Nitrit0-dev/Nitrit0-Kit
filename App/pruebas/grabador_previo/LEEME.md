# Grabador USB: prueba previa

Prototipo desechable. **Borra el pendrive que elijas.** Antes de empezar:

- Desconecta el USB de 4 GB que está dando errores y cualquier disco externo con datos.
- Usa dos pendrives que puedas borrar (mejor uno USB 3.0 rápido y otro USB 2.0 lento) y, para el caso 5, uno que tuviera
  tabla GPT.
- PowerShell **como administrador**. La imagen y esta carpeta, en un disco local.

## Primero, sin riesgo
```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File E:\Nitrit0_Kit\App\pruebas\grabador_previo\Pruebas.ps1
```
```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File E:\Nitrit0_Kit\App\pruebas\grabador_previo\Prueba_Previa.ps1 -Accion Listar
```

Sin `-Ejecutar` las demás acciones solo enseñan qué harían. Con `-Ejecutar` piden escribir `BORRAR DISCO n`.

## Grabar
Cambia el número de disco (`-Disco`) y la ruta de la imagen en cada orden.

Linux o rescate (copia directa):
```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File E:\Nitrit0_Kit\App\pruebas\grabador_previo\Prueba_Previa.ps1 -Accion Directa -Disco 3 -Imagen "D:\isos\ubuntu.iso" -Ejecutar
```

Windows:
```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File E:\Nitrit0_Kit\App\pruebas\grabador_previo\Prueba_Previa.ps1 -Accion Windows -Disco 3 -Imagen "D:\isos\Win11.iso" -Ejecutar
```
Añade `-ComprobarTodo` una vez y apunta cuánto tarda de más.

Conversión de `esd` (no toca ningún disco; necesita una ISO de Media Creation Tool y varios GB libres):
```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File E:\Nitrit0_Kit\App\pruebas\grabador_previo\Prueba_Previa.ps1 -Accion Esd -Imagen "D:\isos\Win11_mct.iso"
```

## Dos a la vez y fallo provocado
Dos consolas de administrador, un pendrive en cada una, misma imagen. Comprueba:
1. El rápido termina sin esperar al lento.
2. Con Windows: la ISO sigue montada hasta que acaba el segundo.
3. Repite y desconecta uno hacia el 30 %: ese debe decir `Falló:` con un motivo y el otro acabar bien. Apunta si la
   consola se queda colgada y cuánto (el corte a los 3 minutos todavía no está hecho).

## Arranque
No instales en un disco con datos: el caso 1 llega a copiar archivos y **borra el disco de destino del equipo de prueba**.

| # | Pendrive | Firmware | Vale si |
|---|---|---|---|
| 1 | Windows 11 con `install.wim` partido | UEFI, arranque seguro sí | Elige edición y copia archivos (hasta un 10 %) |
| 2 | El mismo | BIOS / CSM | Carga el asistente, sin «BOOTMGR is missing» |
| 3 | Linux (directa) | UEFI, arranque seguro sí | GRUB y escritorio Live sin errores de lectura |
| 4 | GParted o Clonezilla (directa) | BIOS / CSM | Menú de arranque y entra |
| 5 | Imagen MBR sobre un pendrive que tenía GPT | UEFI | Sale a la primera en el menú, sin particiones fantasma |
| 6 | Dos a la vez, uno desconectado | En Windows | Uno `Falló`, el otro correcto y arranca |

## Qué apuntar y devolver
Salida completa de la consola, tiempos, modelo de cada pendrive y de cada equipo, y qué casos pasan. Si algo falla, no se
sigue con la pestaña: se vuelve al diseño.

## Lo que este prototipo no hace
Comprobar la huella de la DLL (aquí se compila el `.cs` cada vez), cortar a los 3 minutos sin avance, convertir un `esd`
dentro del modo Windows ni expulsar el pendrive.

## Resultados (2026-11-30)
Pendrive TOSHIBA TransMemory 29,1 GB en puerto USB 3.0, con «Mejor rendimiento». Portátil Lenovo (modelo sin apuntar),
UEFI; arranque seguro activado según el aviso que sale.

| Caso | Imagen | Grabación | Arranque |
|---|---|---|---|
| 3 | `gparted-live-1-8-1-6.iso` (directa) | Correcto, 53 s | Llega al escritorio. Antes del menú sale `error: prohibited by secure boot policy` |
| 1 | `Win11_24H2_Spanish_x64.iso` (Windows) | Correcto, 492 s (partir `install.wim`, 26 s) | Instala y llega a la elección de país: lee el `install.wim` partido |

Defectos que no debe heredar la pestaña:
- La copia del modo Windows no muestra avance y parece colgada.
- La comprobación del modo Windows lee con caché (`Get-FileHash`): puede no estar leyendo del pendrive.
- Con `| Tee-Object` la pregunta de confirmación sale antes que los datos del disco y las tildes se rompen.

Sin probar: casos 2, 4, 5 y 6, conversión de `esd` y `-ComprobarTodo`.
