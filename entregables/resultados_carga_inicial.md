# Resultados – Carga inicial (lote 1)

Archivo: `clientes_lote_inicial.csv` (15 clientes, 11000 a 11014).

```sql
EXEC etl.usp_EjecutarCargaClientes @RutaArchivo = N'C:\SQLData\actividad03\clientes_lote_inicial.csv';
```

## Conteos por capa

| Capa | Tabla | Filas esperadas |
|---|---|---:|
| Bronze | `bronze.ClienteRaw` (lote 1) | 15 |
| Silver | `stage.Cliente` (lote 1) | 15 |
| Silver | `stage.ClienteRechazado` (lote 1) | 0 |
| Gold | `gold.DimCliente` | 15 |
| Gold | `gold.DimClienteSCD2` | 15 (15 actuales, todas versión 1) |
| Gold | `gold.HistClienteSCD4` | 15 (todas `ALTA`, vigentes) |
| Gold | `gold.DimClienteSCD6` | 15 (15 actuales, `CiudadAnterior` NULL) |

## Limpieza aplicada en Silver (ejemplos)

| id_cliente | Valor en Bronze | Valor en Silver |
|---|---|---|
| 11000 | nombre `" Jon Yang "`, correo `JON.YANG@correo.com` | `Jon Yang`, `jon.yang@correo.com` |
| 11001 | segmento `retail` | `Retail` |
| 11002 | ciudad `" Heredia"` | `Heredia` |
| 11003 | nombre `Christy  Zhu` (doble espacio) | `Christy Zhu` |
| 11004 | segmento `pyme` | `PYME` |
| 11013 | nombre `" Ian  Jenkins "` | `Ian Jenkins` |

## Evidencias a capturar

- [ ] `evidencias/01_inicial_lotecarga.png` – bloque V1
- [ ] `evidencias/02_inicial_cuadre.png` – bloque V2 (Cuadre = OK)
- [ ] `evidencias/03_inicial_bronze_vs_stage.png` – Bronze crudo vs Stage limpio
- [ ] `evidencias/04_inicial_dimcliente.png` – bloque V5
