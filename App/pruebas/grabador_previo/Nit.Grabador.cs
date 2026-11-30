// Prototipo (prueba previa): escribe una imagen en un disco físico, o en un archivo para probarlo sin discos.
// C# 5: lo compila Add-Type en Windows PowerShell 5.1.
using System;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using Microsoft.Win32.SafeHandles;

namespace Nit
{
    public static class Grabador
    {
        const uint GENERIC_READ = 0x80000000, GENERIC_WRITE = 0x40000000, COMPARTIR = 3, OPEN_EXISTING = 3;
        const uint SIN_CACHE = 0x20000000 /* NO_BUFFERING */, DIRECTO = 0x80000000 /* WRITE_THROUGH */;
        const uint FSCTL_LOCK_VOLUME = 0x00090018, FSCTL_DISMOUNT_VOLUME = 0x00090020;
        const uint IOCTL_DISK_UPDATE_PROPERTIES = 0x00070140, IOCTL_DISK_GET_LENGTH_INFO = 0x0007405C;
        const int MiB = 1 << 20, BLOQUE = 4 * MiB, ALINEA = 4096;   // 4096 vale para sectores de 512 y de 4096

        [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        static extern SafeFileHandle CreateFileW(string nombre, uint acceso, uint compartir, IntPtr seguridad, uint modo, uint marcas, IntPtr plantilla);
        [DllImport("kernel32.dll", SetLastError = true)]
        static extern bool ReadFile(SafeFileHandle h, IntPtr buffer, int n, out int hechos, IntPtr solapado);
        [DllImport("kernel32.dll", SetLastError = true)]
        static extern bool WriteFile(SafeFileHandle h, IntPtr buffer, int n, out int hechos, IntPtr solapado);
        [DllImport("kernel32.dll", SetLastError = true)]
        static extern bool SetFilePointerEx(SafeFileHandle h, long posicion, IntPtr nueva, uint desde);
        [DllImport("kernel32.dll", SetLastError = true)]
        static extern bool FlushFileBuffers(SafeFileHandle h);
        [DllImport("kernel32.dll", SetLastError = true)]
        static extern bool GetFileSizeEx(SafeFileHandle h, out long tam);
        [DllImport("kernel32.dll", SetLastError = true)]
        static extern bool DeviceIoControl(SafeFileHandle h, uint codigo, IntPtr entrada, int nEntrada, IntPtr salida, int nSalida, out int hechos, IntPtr solapado);
        [DllImport("kernel32.dll", SetLastError = true)]
        static extern IntPtr VirtualAlloc(IntPtr donde, UIntPtr tam, uint tipo, uint proteccion);
        [DllImport("kernel32.dll", SetLastError = true)]
        static extern bool VirtualFree(IntPtr donde, UIntPtr tam, uint tipo);

        static Exception Fallo(string que)
        {
            int codigo = Marshal.GetLastWin32Error();
            return new IOException(que + ": " + new Win32Exception(codigo).Message + " (código " + codigo + ")");
        }

        static SafeFileHandle Abrir(string ruta, uint marcas, string que, uint acceso = GENERIC_READ | GENERIC_WRITE)
        {
            SafeFileHandle h = CreateFileW(ruta, acceso, COMPARTIR, IntPtr.Zero, OPEN_EXISTING, marcas, IntPtr.Zero);
            if (h.IsInvalid) throw Fallo("no se puede abrir " + que + " " + ruta);
            return h;
        }

        static bool Orden(SafeFileHandle h, uint codigo)
        {
            int n;
            return DeviceIoControl(h, codigo, IntPtr.Zero, 0, IntPtr.Zero, 0, out n, IntPtr.Zero);
        }

        static bool EsDisco(string ruta) { return ruta.StartsWith(@"\\.\PhysicalDrive", StringComparison.OrdinalIgnoreCase); }

        static long Tamano(SafeFileHandle h, string ruta)
        {
            long tam;
            if (!EsDisco(ruta))
            {
                if (!GetFileSizeEx(h, out tam)) throw Fallo("no se puede saber el tamaño");
                return tam;
            }
            IntPtr salida = Marshal.AllocHGlobal(8);
            try
            {
                int n;
                if (!DeviceIoControl(h, IOCTL_DISK_GET_LENGTH_INFO, IntPtr.Zero, 0, salida, 8, out n, IntPtr.Zero)) throw Fallo("no se puede saber el tamaño del disco");
                return Marshal.ReadInt64(salida);
            }
            finally { Marshal.FreeHGlobal(salida); }
        }

        static long Redondear(long n) { return (n + ALINEA - 1) / ALINEA * ALINEA; }

        static void Ir(SafeFileHandle h, long posicion)
        {
            if (!SetFilePointerEx(h, posicion, IntPtr.Zero, 0)) throw Fallo("no se puede ir al byte " + posicion);
        }

        static void Escribir(SafeFileHandle h, long posicion, IntPtr buffer, int n)
        {
            Ir(h, posicion);
            int hechos;
            if (!WriteFile(h, buffer, n, out hechos, IntPtr.Zero)) throw Fallo("error al escribir en el byte " + posicion);
            if (hechos != n) throw new IOException("escritura incompleta en el byte " + posicion);
        }

        // Llena «trozo» con n bytes de la imagen desde «posicion»; lo que pase del final queda a cero
        static void Leer(Stream imagen, long posicion, byte[] trozo, int n)
        {
            imagen.Position = posicion;
            int total = 0;
            while (total < n)
            {
                int r = imagen.Read(trozo, total, n - total);
                if (r == 0) break;
                total += r;
            }
            Array.Clear(trozo, total, n - total);
        }

        static string ultimoAviso = "";
        static void Avance(string fase, long hecho, long total)
        {
            string aviso = fase + " " + (total <= 0 ? 100 : hecho * 100 / total);
            if (aviso != ultimoAviso) { Console.WriteLine(aviso); ultimoAviso = aviso; }
        }

        static long Comparar(SafeFileHandle disco, Stream imagen, IntPtr buffer)
        {
            long largo = imagen.Length, todo = Redondear(largo);
            byte[] a = new byte[BLOQUE], b = new byte[BLOQUE];
            Ir(disco, 0);
            for (long pos = 0; pos < largo; pos += BLOQUE)
            {
                int n = (int)Math.Min(BLOQUE, todo - pos), hechos;
                if (!ReadFile(disco, buffer, n, out hechos, IntPtr.Zero)) throw Fallo("error al releer en el byte " + pos);
                int utiles = (int)Math.Min(n, largo - pos);
                Marshal.Copy(buffer, b, 0, Math.Min(hechos, utiles));
                Leer(imagen, pos, a, utiles);
                if (hechos < utiles) return pos + hechos;
                for (int i = 0; i < utiles; i++) if (a[i] != b[i]) return pos + i;
                Avance("comprobar", pos + utiles, largo);
            }
            return -1;
        }

        /// <summary>Primer byte en que «destino» no coincide con la imagen, o -1. Lee sin caché.</summary>
        public static long PrimeraDiferencia(string destino, string imagen)
        {
            IntPtr buffer = VirtualAlloc(IntPtr.Zero, (UIntPtr)BLOQUE, 0x3000, 4);
            if (buffer == IntPtr.Zero) throw Fallo("no hay memoria");
            try
            {
                using (FileStream origen = new FileStream(imagen, FileMode.Open, FileAccess.Read, FileShare.Read))
                using (SafeFileHandle disco = Abrir(destino, SIN_CACHE, "el destino", GENERIC_READ))
                    return Comparar(disco, origen, buffer);
            }
            finally { VirtualFree(buffer, UIntPtr.Zero, 0x8000); }
        }

        public static void Grabar(string destino, string imagen, string[] volumenes, bool comprobar)
        {
            ultimoAviso = "";
            SafeFileHandle[] bloqueados = new SafeFileHandle[volumenes.Length];
            SafeFileHandle disco = null;
            IntPtr buffer = IntPtr.Zero;
            try
            {
                using (FileStream origen = new FileStream(imagen, FileMode.Open, FileAccess.Read, FileShare.Read))
                {
                    long largo = origen.Length, todo = Redondear(largo);
                    if (largo == 0) throw new IOException("la imagen está vacía");
                    for (int i = 0; i < volumenes.Length; i++)
                    {
                        bloqueados[i] = Abrir(volumenes[i].TrimEnd('\\'), 0, "el volumen");
                        bool ok = false;
                        for (int intento = 0; intento < 5 && !ok; intento++)
                        {
                            ok = Orden(bloqueados[i], FSCTL_LOCK_VOLUME);
                            if (!ok && intento < 4) Thread.Sleep(200);
                        }
                        if (!ok) throw Fallo("el volumen " + volumenes[i] + " está en uso: cierra sus ventanas y programas");
                        if (!Orden(bloqueados[i], FSCTL_DISMOUNT_VOLUME)) throw Fallo("no se puede desmontar " + volumenes[i]);
                    }
                    disco = Abrir(destino, SIN_CACHE | DIRECTO, "el destino");
                    long tam = Tamano(disco, destino);
                    if (todo > tam || tam < 2 * MiB) throw new IOException("la imagen no cabe en el destino (" + largo + " bytes en " + tam + ")");
                    buffer = VirtualAlloc(IntPtr.Zero, (UIntPtr)BLOQUE, 0x3000, 4);   // alineada a página y a cero
                    if (buffer == IntPtr.Zero) throw Fallo("no hay memoria");

                    // 1. Sin tablas viejas: primer MiB y último (copia de seguridad GPT)
                    Escribir(disco, 0, buffer, MiB);
                    Escribir(disco, tam - MiB, buffer, MiB);
                    Avance("limpiar", 1, 1);
                    // 2. La imagen desde el MiB 1
                    byte[] trozo = new byte[BLOQUE];
                    for (long pos = MiB; pos < todo; pos += BLOQUE)
                    {
                        int n = (int)Math.Min(BLOQUE, todo - pos);
                        Leer(origen, pos, trozo, n);
                        Marshal.Copy(trozo, 0, buffer, n);
                        Escribir(disco, pos, buffer, n);
                        Avance("cuerpo", pos + n - MiB, todo - MiB);
                    }
                    // 3. El primer MiB al final: hasta ahora Windows no ve ninguna partición
                    int primero = (int)Math.Min(MiB, todo);
                    Leer(origen, 0, trozo, primero);
                    Marshal.Copy(trozo, 0, buffer, primero);
                    Escribir(disco, 0, buffer, primero);
                    Avance("inicio", 1, 1);
                    if (!FlushFileBuffers(disco)) throw Fallo("no se pudo terminar de escribir");
                    if (comprobar)
                    {
                        long mal = Comparar(disco, origen, buffer);
                        if (mal >= 0) throw new IOException("la comprobación no coincide en el byte " + mal);
                    }
                    // Con el disco aún abierto, que Windows lea la tabla nueva
                    if (EsDisco(destino) && !Orden(disco, IOCTL_DISK_UPDATE_PROPERTIES)) Console.WriteLine("aviso Windows no ha releído la tabla: saca y vuelve a poner el pendrive");
                }
            }
            finally
            {
                if (buffer != IntPtr.Zero) VirtualFree(buffer, UIntPtr.Zero, 0x8000);
                if (disco != null) disco.Dispose();
                foreach (SafeFileHandle v in bloqueados) if (v != null) v.Dispose();
            }
        }
    }
}
