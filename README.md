# Actividad 03 – Carga de datos y dimensiones lentamente cambiantes (SCD)

Proceso ETL con arquitectura **Medallion** (Bronze → Silver → Gold) en **SQL Server**, solo con T-SQL y `BULK INSERT`. La capa Gold aplica **SCD0, SCD1, SCD2, SCD3, SCD4 y SCD6** sobre una dimensión de clientes.

Basado en el proyecto anterior del equipo `sql-data-warehouse-medallion`, adaptado al escenario de la actividad.

## Estructura

```text
actividad-03-medallion-scd/
├── README.md
├── docs/                 arquitectura, reglas SCD y diagrama
├── data/source/          CSV de entrada (lote inicial y posterior)
├── sql/                  scripts 00 a 07 (ejecutar en orden)
├── logs/ejecuciones.md   bitácora de lotes y conteos
└── entregables/          resultados y capturas (evidencias/)
```

| Capa | Esquema SQL Server | Tablas |
|---|---|---|
| Bronze | `bronze` | `ClienteRaw` (+ `ClienteLanding` temporal) |
| Silver | `stage` | `Cliente`, `ClienteRechazado` |
| Gold | `gold` | `DimCliente`, `DimClienteSCD2`, `HistClienteSCD4`, `DimClienteSCD6` |
| Control | `etl` | `LoteCarga`, `LogEjecucion`, `AlertaCambioSCD0` |

## Requisitos

- SQL Server 2017 o superior (se usan `CONCAT_WS`, `CREATE OR ALTER`, `DROP ... IF EXISTS` y `CODEPAGE = '65001'`).
- SQL Server Management Studio (SSMS) o Azure Data Studio.

## Paso 1 – Colocar los CSV

`BULK INSERT` lee el archivo **desde el servicio de SQL Server**, no desde tu usuario. Lo más seguro:

1. Crear la carpeta `C:\SQLData\actividad03\`.
2. Copiar ahí `data/source/clientes_lote_inicial.csv` y `data/source/clientes_lote_posterior.csv`.
3. Si aparece *"Cannot bulk load because the file could not be opened"*, dar permiso de lectura a la carpeta a la cuenta del servicio (por ejemplo `NT Service\MSSQLSERVER`, o `Everyone` solo para la práctica).

> Si se usa otra carpeta, cambiar la ruta en el Paso 3.

## Paso 2 – Crear la base y los objetos (ejecutar en orden en SSMS)

| Orden | Script | Qué hace |
|---|---|---|
| 1 | `sql/00_crear_base_datos_y_esquemas.sql` | Crea `Actividad03_MedallionSCD` y los esquemas `etl`, `bronze`, `stage`, `gold`. |
| 2 | `sql/01_crear_tablas_bronze_stage.sql` | Tablas de control, Bronze y Stage. |
| 3 | `sql/02_cargar_archivos_a_bronze.sql` | Procedimiento de ingesta `bronze.usp_CargarClienteRaw`. |
| 4 | `sql/03_transformar_y_validar_stage.sql` | Procedimiento de limpieza/validación `stage.usp_TransformarCliente`. |
| 5 | `sql/04_crear_dimensiones_gold.sql` | Tablas Gold y alerta SCD0. |
| 6 | `sql/05_aplicar_scd0_scd1_scd2.sql` | Procedimiento `gold.usp_AplicarSCD0_SCD1_SCD2`. |
| 7 | `sql/06_aplicar_scd3_scd4_scd6.sql` | Procedimiento `gold.usp_AplicarSCD3_SCD4_SCD6` y orquestador `etl.usp_EjecutarCargaClientes`. |

## Paso 3 – Ejecutar las cargas

```sql
USE Actividad03_MedallionSCD;

-- 1) Carga inicial
EXEC etl.usp_EjecutarCargaClientes @RutaArchivo = N'C:\SQLData\actividad03\clientes_lote_inicial.csv';

-- 2) Carga posterior (nuevos, cambios e inválidos)
EXEC etl.usp_EjecutarCargaClientes @RutaArchivo = N'C:\SQLData\actividad03\clientes_lote_posterior.csv';

-- 3) Reproceso de la carga posterior: no debe duplicar nada
EXEC etl.usp_EjecutarCargaClientes @RutaArchivo = N'C:\SQLData\actividad03\clientes_lote_posterior.csv';
```

## Paso 4 – Verificar

Abrir `sql/07_consultas_verificacion.sql` y ejecutar cada bloque. Guardar capturas en `entregables/evidencias/` y completar `logs/ejecuciones.md`.

Resultados esperados: `entregables/resultados_carga_inicial.md` y `entregables/resultados_carga_posterior.md`.

## Documentación

- `docs/arquitectura-medallion.md` – capas, validaciones, reproceso.
- `docs/reglas-scd.md` – asignación de atributos a cada método SCD y justificación.
- `docs/diagrama-flujo.png` – diagrama del proceso ETL.

## Equipo y distribución del trabajo

| Parte | Integrante | Contenido |
|---|---|---|
| 1 – Estructura, datos y Bronze | Integrante 1 | `README.md`, `data/`, scripts 00–02, `docs/arquitectura-medallion.md`, `docs/diagrama-flujo.png`, `logs/` |
| 2 – Silver y Gold (SCD0, 1, 2) | Integrante 2 | scripts 03–05, `docs/reglas-scd.md` |
| 3 – Gold (SCD3, 4, 6) y verificación | Integrante 3 | scripts 06–07, `entregables/` |
