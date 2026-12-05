# Bitácora de ejecuciones

Completar después de cada corrida con el resultado de `SELECT * FROM etl.LoteCarga` y `SELECT * FROM etl.LogEjecucion` (script 07, bloques V1 y V10).

## Resumen por lote

| Lote | Archivo | Fecha/hora | Estado | Bronze | Stage | Rechazadas | Nuevos Gold | Modificados Gold | Sin cambio | Alertas SCD0 |
|---|---|---|---|---:|---:|---:|---:|---:|---:|---:|
| 1 | clientes_lote_inicial.csv | _(completar)_ | COMPLETADO | 15 | 15 | 0 | 15 | 0 | 0 | 0 |
| 2 | clientes_lote_posterior.csv | _(completar)_ | COMPLETADO | 14 | 8 | 6 | 2 | 4 | 2 | 1 |
| 2 (reproceso) | clientes_lote_posterior.csv | _(completar)_ | COMPLETADO | 0 filas nuevas | 8 | 6 | 0 | 0 | 8 | 0 nuevas |

> Los valores son los **esperados**. Si el resultado real difiere, anotarlo aquí con la explicación.

## Errores encontrados

| Fecha | Lote | Paso | Error | Solución |
|---|---|---|---|---|
| _(ej.)_ | 1 | BRONZE | Cannot bulk load... file could not be opened | Se movieron los CSV a `C:\SQLData\actividad03` y se dio permiso de lectura al servicio |

## Notas

- El reproceso no inserta filas en Bronze (el log muestra *"Archivo ya ingerido: no se duplica Bronze"*) y en Gold todos los pasos reportan 0 filas.
