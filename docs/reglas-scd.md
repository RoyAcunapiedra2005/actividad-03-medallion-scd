# Reglas SCD aplicadas

La clasificación se hace **por atributo**. Clave de negocio: `id_cliente` (`IdCliente`). Claves sustitutas: `ClienteKey` (dimensión actual) y `ClienteSK` (tablas con versiones).

| Método | Atributo | Tabla Gold | Regla implementada | Script |
|---|---|---|---|---|
| **SCD0** | `fecha_registro` | `gold.DimCliente` | Se guarda en la alta y nunca se actualiza. Si llega un valor distinto, se registra en `etl.AlertaCambioSCD0` y se conserva el original. | 05 |
| **SCD1** | `nombre`, `correo` | `gold.DimCliente` | `UPDATE` directo, sin historial. | 05 |
| **SCD2** | `segmento` | `gold.DimClienteSCD2` | Se cierra la versión vigente (`FechaFin = fecha_actualizacion`, `EsActual = 0`) y se inserta otra con `NumeroVersion + 1`. | 05 |
| **SCD3** | `ciudad` | `gold.DimCliente` | `CiudadAnterior = CiudadActual`, `CiudadActual = nueva`, `FechaCambioCiudad`. Solo se guarda un valor previo. | 06 |
| **SCD4** | `nombre`, `correo`, `ciudad`, `segmento` | `gold.DimCliente` + `gold.HistClienteSCD4` | La dimensión guarda solo el estado actual (`SegmentoActual`, etc.). La tabla histórica separada guarda una foto por cada cambio, con `VigenteDesde`/`VigenteHasta` y la lista de atributos que cambiaron. | 06 |
| **SCD6** | `segmento` + `ciudad` | `gold.DimClienteSCD6` | Tipo 2: nueva versión cuando cambia el segmento. Tipo 1: `CiudadActual` se sobrescribe en **todas** las filas del cliente. Tipo 3: `CiudadAnterior` guarda la ciudad previa. `CiudadHistorica` guarda la ciudad vigente cuando nació la versión. | 06 |

## Por qué se eligió cada método (justificación para la defensa)

- **fecha_registro – SCD0:** es la fecha en que el cliente entró a la empresa; es un hecho histórico que no debería cambiar. Si el sistema origen la cambia, probablemente es un error, y por eso se reporta en vez de aplicarse.
- **correo – SCD1:** al negocio le interesa el correo vigente para contactar al cliente; el correo viejo no aporta al análisis.
- **segmento – SCD2:** las ventas deben analizarse según el segmento que tenía el cliente **en el momento** de la venta. Si se sobrescribiera, los reportes históricos cambiarían.
- **ciudad – SCD3:** basta con comparar la ciudad actual con la anterior (por ejemplo, clientes que se mudaron); no se necesita la historia completa.
- **SCD4:** la dimensión actual queda pequeña y rápida para consultas del día a día, y la historia completa vive en otra tabla para auditoría.
- **SCD6:** permite analizar por el segmento histórico y, al mismo tiempo, agrupar todas las versiones por la ciudad actual del cliente.

## Fechas de vigencia

- Intervalo semiabierto **[FechaInicio, FechaFin)**.
- Primera versión: `FechaInicio = fecha_registro`.
- Cambio: la versión anterior termina y la nueva empieza en la `fecha_actualizacion` del registro recibido.
- Fila vigente: `FechaFin = '9999-12-31'` y `EsActual = 1`.

Consulta "a una fecha": `WHERE @Fecha >= FechaInicio AND @Fecha < FechaFin`.

## Casos de la carga posterior

| Cliente | Cambio recibido | Resultado esperado |
|---|---|---|
| 11000 | correo `jon.yang@correo.com` → `jon.yang@empresa.cr` | SCD1: se sobrescribe. SCD4: nueva foto (`correo`). |
| 11001 | segmento Retail → Premium | SCD2 y SCD6: versión 2. SCD4: nueva foto (`segmento`). |
| 11002 | ciudad Heredia → Alajuela | SCD3: actual Alajuela, anterior Heredia. SCD6: ciudad actual/anterior en todas sus filas, sin versión nueva. SCD4: nueva foto. |
| 11003 | fecha_registro 2025-10-06 → 2024-01-15 | SCD0: alerta; Gold conserva 2025-10-06. |
| 11004 | segmento PYME → Corporativo y ciudad San José → Puntarenas | SCD2/SCD6: versión 2; SCD3 actualizado; SCD4: foto con `ciudad, segmento`. |
| 11005 | sin cambios | No se modifica nada. |
| 11015, 11016 | clientes nuevos | Alta en las cuatro tablas Gold. |
