# Resultados – Carga posterior (lote 2) y reproceso

Archivo: `clientes_lote_posterior.csv` (14 filas: cambios, clientes nuevos, un duplicado y registros inválidos).

```sql
EXEC etl.usp_EjecutarCargaClientes @RutaArchivo = N'C:\SQLData\actividad03\clientes_lote_posterior.csv';
```

## Conteos por capa

| Capa | Tabla | Esperado |
|---|---|---:|
| Bronze | `bronze.ClienteRaw` (lote 2) | 14 |
| Silver | `stage.Cliente` (lote 2) | 8 |
| Silver | `stage.ClienteRechazado` (lote 2) | 6 |
| Cuadre | 14 = 8 + 6 | OK |
| Gold | Clientes nuevos | 2 (11015, 11016) |
| Gold | Clientes modificados | 4 (11000, 11001, 11002, 11004) |
| Gold | Sin cambio | 2 (11003, 11005) |
| Gold | Alertas SCD0 | 1 (11003) |

## Registros rechazados (Silver)

| Fila | id_cliente | Motivo |
|---:|---|---|
| 8 | 11016 | id_cliente duplicado en el lote; se conservó la fila con fecha_actualizacion más reciente (fila 9) |
| 10 | ABC | id_cliente no es un entero positivo |
| 11 | 11018 | correo con formato inválido (`clarence.rai-correo.com`) |
| 12 | 11019 | segmento fuera de catálogo (`VIP`) |
| 13 | 11020 | nombre vacío |
| 14 | 11021 | fecha_registro inválida (`2026-11-31`) |

## Un caso por método

| Método | Cliente | Antes | Después |
|---|---|---|---|
| SCD0 | 11003 | fecha_registro 2025-10-06 | Se conserva 2025-10-06. Alerta: recibido 2024-01-15. |
| SCD1 | 11000 | correo jon.yang@correo.com | jon.yang@empresa.cr (sin historial) |
| SCD2 | 11001 | v1 Retail [2025-10-06, 9999-12-31) | v1 Retail [2025-10-06, 2026-12-01) `EsActual=0` · v2 Premium [2026-12-01, 9999-12-31) `EsActual=1` |
| SCD3 | 11002 | CiudadActual Heredia, Anterior NULL | CiudadActual Alajuela, Anterior Heredia |
| SCD4 | 11004 | DimCliente: PYME / San José | DimCliente: Corporativo / Puntarenas. Historial: foto ALTA cerrada al 2026-12-01 + foto CAMBIO (`ciudad, segmento`) vigente |
| SCD6 | 11004 | v1 PYME, CiudadHistorica San José | v1 PYME, CiudadHistorica San José, **CiudadActual Puntarenas, CiudadAnterior San José** (cerrada) · v2 Corporativo, CiudadHistorica Puntarenas, CiudadActual Puntarenas, CiudadAnterior San José (actual) |

## Totales Gold después del lote 2 (bloque V9)

| Tabla | Filas | Actuales / vigentes |
|---|---:|---:|
| `gold.DimCliente` | 17 | 17 |
| `gold.DimClienteSCD2` | 19 | 17 |
| `gold.HistClienteSCD4` | 21 | 17 |
| `gold.DimClienteSCD6` | 19 | 17 |

## Reproceso del mismo archivo

Al ejecutar otra vez el lote posterior:

- Bronze: *"Archivo ya ingerido: no se duplica Bronze"* (0 filas nuevas).
- Silver: se regeneran las mismas 8 válidas y 6 rechazadas del lote 2 (sin duplicar).
- Gold: todos los pasos reportan 0 filas; log `REPROCESO -> nuevos: 0, modificados: 0, sin cambio: 8`.
- Totales Gold iguales a la tabla anterior; las consultas del bloque V8 devuelven 0 filas.

## Evidencias a capturar

- [ ] `evidencias/05_posterior_lotecarga.png` – V1
- [ ] `evidencias/06_posterior_cuadre.png` – V2
- [ ] `evidencias/07_rechazados.png` – V4
- [ ] `evidencias/08_scd0.png` … `13_scd6.png` – V6 (una por método)
- [ ] `evidencias/14_reproceso_sin_duplicados.png` – V8 y V9 después del reproceso
