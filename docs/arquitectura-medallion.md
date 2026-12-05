# Arquitectura Medallion – Actividad 03

![Diagrama del flujo](diagrama-flujo.png)

## Recorrido

```
archivos CSV (data/source)
   -> bronze.ClienteLanding (BULK INSERT, temporal)
   -> bronze.ClienteRaw            (Bronze: crudo + metadatos de lote)
   -> stage.Cliente / stage.ClienteRechazado   (Silver: limpieza y calidad)
   -> gold.DimCliente, gold.DimClienteSCD2, gold.HistClienteSCD4, gold.DimClienteSCD6  (Gold: SCD)
   -> sql/07_consultas_verificacion.sql
```

## Responsabilidad de cada capa

| Capa | Esquema | Objetos | Qué hace | Qué NO hace |
|---|---|---|---|---|
| Bronze | `bronze` | `ClienteLanding`, `vw_ClienteLanding`, `ClienteRaw` | Guarda cada archivo tal como llegó, todo como texto, con `LoteCargaId`, `ArchivoOrigen`, `FechaIngesta` y `NumeroFila`. Solo hace `INSERT`. | No limpia, no valida, no aplica SCD, no actualiza lotes anteriores. |
| Silver | `stage` | `fn_LimpiarTexto`, `Cliente`, `ClienteRechazado` | Recorta espacios, normaliza correo y segmento, convierte tipos, valida campos, resuelve duplicados por `id_cliente` y separa los rechazados con su motivo. | No guarda historial. |
| Gold | `gold` | `DimCliente`, `DimClienteSCD2`, `HistClienteSCD4`, `DimClienteSCD6` | Aplica las reglas SCD0, 1, 2, 3, 4 y 6. | No lee de Bronze: solo de `stage.Cliente`. |
| Control | `etl` | `LoteCarga`, `LogEjecucion`, `AlertaCambioSCD0`, `fn_LoteSuperado`, `usp_EjecutarCargaClientes` | Registra lotes, estados, conteos por capa, bitácora y alertas SCD0. Orquesta el flujo. | — |

## Ciclo de vida de un lote (`etl.LoteCarga.Estado`)

`INICIADO` → `BRONZE_OK` → `SILVER_OK` → `COMPLETADO` (o `ERROR` en cualquier paso).

## Validaciones de Silver

| Regla | Motivo registrado |
|---|---|
| `id_cliente` vacío o no entero positivo | `id_cliente vacio` / `id_cliente no es un entero positivo` |
| `nombre` vacío | `nombre vacio` |
| `correo` vacío o sin forma `algo@dominio.ext` | `correo vacio` / `correo con formato invalido` |
| `ciudad` vacía | `ciudad vacia` |
| `segmento` fuera de catálogo | `segmento fuera de catalogo (Retail, PYME, Corporativo, Premium)` |
| Fechas vacías o inválidas (AAAA-MM-DD) | `fecha_registro invalida ...` / `fecha_actualizacion invalida ...` |
| `fecha_actualizacion < fecha_registro` | `fecha_actualizacion anterior a fecha_registro` |
| `id_cliente` repetido en el mismo archivo | se conserva la fila con `fecha_actualizacion` más reciente; las demás: `id_cliente duplicado en el lote ...` |

Una fila puede acumular varios motivos (se separan con `;`).

**Normalización:** espacios al inicio/fin y dobles, TAB, CR/LF y BOM se eliminan; el correo pasa a minúsculas; el segmento se lleva al catálogo (`retail` → `Retail`, `pyme` → `PYME`).

## Reproceso sin duplicados

1. **Bronze:** si el archivo ya fue ingerido (`ArchivoOrigen` con estado distinto de `ERROR`), no se insertan filas nuevas; se reutiliza el lote.
2. **Silver:** borra y regenera solo las filas del lote que se procesa.
3. **Gold:** cada paso compara contra lo que ya existe; si no hay diferencias, no inserta ni actualiza nada. Los índices únicos filtrados (`EsActual = 1`, `EsVigente = 1`) impiden dos filas vigentes para un mismo cliente.
4. **Orden de lotes:** `etl.fn_LoteSuperado` impide aplicar en Gold un lote viejo si ya se completó uno posterior.
