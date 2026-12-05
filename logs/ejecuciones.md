# Bitácora de ejecuciones

**Servidor:** SQL Server 2025 (RTM) 17.0.1000.7 – instancia `MSSQLSERVER` (localhost)
**Base de datos:** `Actividad03_MedallionSCD`
**Cuenta del servicio:** `NT Service\MSSQLSERVER`
**Ruta de los CSV:** `C:\SQLData\actividad03\`
**Fecha de ejecución:** 2026-12-04

Fuente: `etl.LoteCarga` (bloque V1), `etl.LogEjecucion` (bloque V10) y las capturas de `entregables/evidencias/`.

---

## 1. Creación de objetos

| Hora | Script | Resultado |
|---|---|---|
| 19:46 | `00_crear_base_datos_y_esquemas.sql` | OK – esquemas `bronze`, `etl`, `gold`, `stage` |
| 19:46:33 | `01_crear_tablas_bronze_stage.sql` | OK – "Tablas de control, Bronze y Stage creadas." |
| 19:46:55 | `02_cargar_archivos_a_bronze.sql` | OK |
| 19:47:05 | `03_transformar_y_validar_stage.sql` | OK |
| 19:47:15 | `04_crear_dimensiones_gold.sql` | OK – "Modelo Gold creado." |
| 19:47:23 | `05_aplicar_scd0_scd1_scd2.sql` | OK |
| 19:47:32 | `06_aplicar_scd3_scd4_scd6.sql` | OK |

> SSMS mostró errores en rojo en el editor (IntelliSense) porque su caché aún no conocía las tablas nuevas. No eran errores reales: la pestaña Mensajes indicó que todo se completó correctamente. Se corrige con *Editar → IntelliSense → Actualizar caché local* (Ctrl+Shift+R).

---

## 2. Resumen por lote (`etl.LoteCarga`)

| Lote | Archivo | Inicio | Fin | Estado | Bronze | Stage | Rechazadas | Nuevos Gold | Modificados Gold | Sin cambio | Alertas SCD0 |
|---:|---|---|---|---|---:|---:|---:|---:|---:|---:|---:|
| 1 | clientes_lote_inicial.csv | 19:49:35 | 19:49:35 | **ERROR** | – | – | – | – | – | – | – |
| 2 | clientes_lote_inicial.csv | 19:51:34 | 19:51:34 | COMPLETADO | 15 | 15 | 0 | 15 | 0 | 0 | 0 |
| 3 | clientes_lote_posterior.csv | 19:52:33 | 19:52:33 | COMPLETADO | 14 | 8 | 6 | 2 | 4 | 2 | 1 |
| 3 (reproceso) | clientes_lote_posterior.csv | 19:53 | – | COMPLETADO | 0 filas nuevas | 8 | 6 | 0 | 0 | 8 | 0 nuevas |

**Cuadre Bronze = Stage + Rechazadas (V2):** lote 2 → 15 = 15 + 0 **OK** · lote 3 → 14 = 8 + 6 **OK**.

---

## 3. Detalle por paso (`etl.LogEjecucion`)

### Lote 1 – carga inicial (fallida)
| Capa | Paso | Filas | Mensaje |
|---|---|---:|---|
| BRONZE | ERROR en ingesta | – | Cannot bulk load. The file "C:\SQLData\actividad03\clientes_lote_inicial.csv" does not exist or you don't have file access rights. (Mens. 4860) |

### Lote 2 – carga inicial
| Capa | Paso | Filas |
|---|---|---:|
| BRONZE | Ingesta de archivo a bronze.ClienteRaw | 15 |
| SILVER | Filas válidas en stage.Cliente | 15 |
| SILVER | Filas rechazadas en stage.ClienteRechazado | 0 |
| GOLD | Altas en gold.DimCliente | 15 |
| GOLD | SCD0 cambios detectados y no aplicados | 0 |
| GOLD | SCD1 filas sobrescritas (nombre/correo) | 0 |
| GOLD | SCD2 nuevas versiones por segmento | 0 |
| GOLD | SCD2 versiones iniciales (altas) | 15 |
| GOLD | SCD3 / SCD4 / SCD6 cambios | 0 |
| GOLD | SCD4 fotos iniciales (altas) en historial | 15 |
| GOLD | SCD6 versiones iniciales (altas) | 15 |
| ETL | Lote completado | – |

### Lote 3 – carga posterior
| Capa | Paso | Filas | Clientes |
|---|---|---:|---|
| BRONZE | Ingesta de archivo a bronze.ClienteRaw | 14 | – |
| SILVER | Filas válidas en stage.Cliente | 8 | 11000–11005, 11015, 11016 |
| SILVER | Filas rechazadas en stage.ClienteRechazado | 6 | ver sección 4 |
| GOLD | Altas en gold.DimCliente | 2 | 11015, 11016 |
| GOLD | SCD0 cambios detectados y no aplicados | 1 | 11003 |
| GOLD | SCD1 filas sobrescritas (nombre/correo) | 1 | 11000 |
| GOLD | SCD2 nuevas versiones por segmento | 2 | 11001, 11004 |
| GOLD | SCD2 versiones iniciales (altas) | 2 | 11015, 11016 |
| GOLD | SCD3 cambios de ciudad | 2 | 11002, 11004 |
| GOLD | SCD4 segmento actualizado en tabla actual | 2 | 11001, 11004 |
| GOLD | SCD4 fotos nuevas por cambio en historial | 4 | 11000, 11001, 11002, 11004 |
| GOLD | SCD4 fotos iniciales (altas) en historial | 2 | 11015, 11016 |
| GOLD | SCD6 ciudad actual/anterior actualizada | 2 | 11002, 11004 |
| GOLD | SCD6 nuevas versiones por segmento | 2 | 11001, 11004 |
| GOLD | SCD6 versiones iniciales (altas) | 2 | 11015, 11016 |
| ETL | Lote completado | – | – |

### Lote 3 – reproceso
| Capa | Paso | Filas |
|---|---|---:|
| BRONZE | Archivo ya ingerido: no se duplica Bronze | 0 |
| SILVER | Filas válidas / rechazadas (se regeneran solo para el lote 3) | 8 / 6 |
| GOLD | Todos los pasos SCD0–SCD6 | 0 |
| ETL | Reproceso del lote: `REPROCESO -> nuevos: 0, modificados: 0, sin cambio: 8` | 0 |

---

## 4. Registros rechazados (lote 3)

| Fila | id_cliente | Motivo |
|---:|---|---|
| 8 | 11016 | id_cliente duplicado en el lote; se conservó la fila con fecha_actualizacion más reciente |
| 10 | ABC | id_cliente no es un entero positivo |
| 11 | 11018 | correo con formato inválido |
| 12 | 11019 | segmento fuera de catálogo (VIP) |
| 13 | 11020 | nombre vacío |
| 14 | 11021 | fecha_registro inválida (2026-11-31) |

---

## 5. Estado final de Gold (V9) y pruebas de no duplicación (V8)

| Tabla | Filas | Actuales / vigentes |
|---|---:|---:|
| gold.DimCliente | 17 | 17 |
| gold.DimClienteSCD2 | 19 | 17 |
| gold.HistClienteSCD4 | 21 | 17 |
| gold.DimClienteSCD6 | 19 | 17 |

Las seis consultas de V8 devolvieron **0 filas**: no hay clientes duplicados, no hay más de una versión vigente por cliente, ningún archivo se cargó dos veces en Bronze y todos los clientes de Silver llegaron a Gold. Los totales no cambiaron después del reproceso.

---

## 6. Errores encontrados

| Hora | Lote | Paso | Error | Causa | Solución |
|---|---:|---|---|---|---|
| 19:49:35 | 1 | BRONZE | Mens. 4860: *Cannot bulk load... does not exist or you don't have file access rights* | `BULK INSERT` lee el archivo con la cuenta del servicio (`NT Service\MSSQLSERVER`), no con el usuario de Windows; la carpeta `C:\SQLData` no estaba lista o no tenía permiso de lectura para el servicio. | Se creó `C:\SQLData\actividad03`, se copiaron los CSV y se dio permiso de lectura. La siguiente ejecución (lote 2) cargó correctamente. |

**Efecto en los datos:** el lote 1 quedó registrado como `ERROR` y sin filas en Bronze. Por eso los lotes válidos son el 2 (inicial) y el 3 (posterior). El control de reproceso ignora los lotes en `ERROR`, así que reintentar no duplicó información.

---

## 7. Observaciones

- La limpieza de Silver funcionó: por ejemplo `" Jon Yang "` → `Jon Yang`, `JON.YANG@correo.com` → `jon.yang@correo.com`, `retail` → `Retail`, `" Heredia"` → `Heredia`.
- SCD0: 11003 envió `fecha_registro = 2024-01-15`; Gold conservó `2025-10-06` y quedó la alerta en `etl.AlertaCambioSCD0`.
- El cliente 11005 llegó sin cambios y no se modificó en ninguna tabla.
