/* =====================================================================
   Script 07: Consultas de verificacion (evidencias para la defensa)
   Ejecutar por secciones (seleccionar el bloque y F5).
   ===================================================================== */
USE Actividad03_MedallionSCD;
GO

/* ---------------------------------------------------------------------
   V1. Lotes procesados y conteos por capa
   --------------------------------------------------------------------- */
SELECT LoteCargaId, ArchivoOrigen, Estado,
       FilasBronze, FilasStage, FilasRechazadas,
       FilasNuevasGold, FilasModificadasGold, FilasSinCambioGold, AlertasSCD0,
       FechaInicio, FechaFin
FROM etl.LoteCarga
ORDER BY LoteCargaId;

/* ---------------------------------------------------------------------
   V2. Integridad entre capas: Bronze = Stage + Rechazados (por lote)
   --------------------------------------------------------------------- */
SELECT l.LoteCargaId,
       l.ArchivoOrigen,
       b.FilasBronze,
       s.FilasStage,
       r.FilasRechazadas,
       CASE WHEN b.FilasBronze = s.FilasStage + r.FilasRechazadas
            THEN 'OK' ELSE 'REVISAR' END AS Cuadre
FROM etl.LoteCarga AS l
CROSS APPLY (SELECT COUNT(*) AS FilasBronze     FROM bronze.ClienteRaw       WHERE LoteCargaId = l.LoteCargaId) AS b
CROSS APPLY (SELECT COUNT(*) AS FilasStage      FROM stage.Cliente           WHERE LoteCargaId = l.LoteCargaId) AS s
CROSS APPLY (SELECT COUNT(*) AS FilasRechazadas FROM stage.ClienteRechazado  WHERE LoteCargaId = l.LoteCargaId) AS r
ORDER BY l.LoteCargaId;

/* ---------------------------------------------------------------------
   V3. Datos crudos en Bronze (sin modificar) del ultimo lote
   --------------------------------------------------------------------- */
SELECT LoteCargaId, ArchivoOrigen, FechaIngesta, NumeroFila,
       id_cliente, nombre, correo, ciudad, segmento, fecha_registro, fecha_actualizacion
FROM bronze.ClienteRaw
WHERE LoteCargaId = (SELECT MAX(LoteCargaId) FROM bronze.ClienteRaw)
ORDER BY NumeroFila;

/* ---------------------------------------------------------------------
   V4. Registros rechazados en Silver y su motivo
   --------------------------------------------------------------------- */
SELECT LoteCargaId, NumeroFila, id_cliente, nombre, correo, segmento,
       fecha_registro, MotivoRechazo
FROM stage.ClienteRechazado
ORDER BY LoteCargaId, NumeroFila;

/* ---------------------------------------------------------------------
   V5. Estado actual (gold.DimCliente) - SCD0, SCD1, SCD3 y actual SCD4
   --------------------------------------------------------------------- */
SELECT ClienteKey, IdCliente, FechaRegistro AS [FechaRegistro (SCD0)],
       Nombre AS [Nombre (SCD1)], Correo AS [Correo (SCD1)],
       CiudadActual AS [CiudadActual (SCD3)], CiudadAnterior AS [CiudadAnterior (SCD3)],
       SegmentoActual, LoteCargaIdAlta, LoteCargaIdUltimoCambio
FROM gold.DimCliente
ORDER BY IdCliente;

/* ---------------------------------------------------------------------
   V6. Un caso por metodo (clientes de la carga posterior)
   --------------------------------------------------------------------- */
-- SCD0: 11003 recibio otra fecha_registro, pero se conserva la original
SELECT 'SCD0' AS Metodo, a.IdCliente, a.ValorGuardado, a.ValorRecibido, a.Accion,
       d.FechaRegistro AS ValorEnGold
FROM etl.AlertaCambioSCD0 AS a
JOIN gold.DimCliente AS d ON d.IdCliente = a.IdCliente;

-- SCD1: 11000 cambio de correo (se sobrescribe, no hay historial)
SELECT 'SCD1' AS Metodo, IdCliente, Nombre, Correo, LoteCargaIdUltimoCambio
FROM gold.DimCliente WHERE IdCliente = 11000;

-- SCD2: 11001 y 11004 cambiaron de segmento (2 versiones cada uno)
SELECT 'SCD2' AS Metodo, ClienteSK, IdCliente, Segmento, NumeroVersion,
       FechaInicio, FechaFin, EsActual
FROM gold.DimClienteSCD2
WHERE IdCliente IN (11001, 11004)
ORDER BY IdCliente, NumeroVersion;

-- SCD3: 11002 y 11004 cambiaron de ciudad
SELECT 'SCD3' AS Metodo, IdCliente, CiudadActual, CiudadAnterior, FechaCambioCiudad
FROM gold.DimCliente
WHERE CiudadAnterior IS NOT NULL;

-- SCD4: tabla actual + historial separado
SELECT 'SCD4-actual' AS Metodo, IdCliente, Nombre, Correo, CiudadActual, SegmentoActual
FROM gold.DimCliente WHERE IdCliente IN (11000, 11001, 11002, 11004);

SELECT 'SCD4-historial' AS Metodo, IdCliente, Nombre, Correo, Ciudad, Segmento,
       VigenteDesde, VigenteHasta, EsVigente, TipoMovimiento, AtributosCambiados
FROM gold.HistClienteSCD4
WHERE IdCliente IN (11000, 11001, 11002, 11004)
ORDER BY IdCliente, HistClienteId;

-- SCD6: historial por segmento + ciudad actual (tipo 1) + ciudad anterior (tipo 3)
SELECT 'SCD6' AS Metodo, ClienteSK, IdCliente, Segmento, NumeroVersion,
       CiudadHistorica, CiudadActual, CiudadAnterior, FechaInicio, FechaFin, EsActual
FROM gold.DimClienteSCD6
WHERE IdCliente IN (11001, 11002, 11004)
ORDER BY IdCliente, NumeroVersion;

/* ---------------------------------------------------------------------
   V7. Consulta "en una fecha": segmento de cada cliente al 2026-11-15
   (demuestra para que sirven las vigencias de SCD2)
   --------------------------------------------------------------------- */
DECLARE @Fecha DATE = '2026-11-15';
SELECT IdCliente, Segmento, FechaInicio, FechaFin
FROM gold.DimClienteSCD2
WHERE @Fecha >= FechaInicio AND @Fecha < FechaFin
ORDER BY IdCliente;
GO

/* ---------------------------------------------------------------------
   V8. Pruebas de NO duplicacion (todas deben devolver 0 filas)
   --------------------------------------------------------------------- */
-- Mas de una fila por cliente en la dimension actual
SELECT IdCliente, COUNT(*) AS Filas FROM gold.DimCliente GROUP BY IdCliente HAVING COUNT(*) > 1;
-- Mas de una version actual en SCD2 / SCD6 / foto vigente en SCD4
SELECT IdCliente, COUNT(*) AS Actuales FROM gold.DimClienteSCD2  WHERE EsActual = 1  GROUP BY IdCliente HAVING COUNT(*) > 1;
SELECT IdCliente, COUNT(*) AS Actuales FROM gold.DimClienteSCD6  WHERE EsActual = 1  GROUP BY IdCliente HAVING COUNT(*) > 1;
SELECT IdCliente, COUNT(*) AS Vigentes FROM gold.HistClienteSCD4 WHERE EsVigente = 1 GROUP BY IdCliente HAVING COUNT(*) > 1;
-- Mismo archivo cargado dos veces en Bronze
SELECT ArchivoOrigen, COUNT(DISTINCT LoteCargaId) AS Lotes
FROM bronze.ClienteRaw GROUP BY ArchivoOrigen HAVING COUNT(DISTINCT LoteCargaId) > 1;
-- Clientes de Silver que no llegaron a Gold
SELECT s.LoteCargaId, s.IdCliente
FROM stage.Cliente AS s
LEFT JOIN gold.DimCliente AS d ON d.IdCliente = s.IdCliente
WHERE d.IdCliente IS NULL;

/* ---------------------------------------------------------------------
   V9. Totales por tabla Gold
   --------------------------------------------------------------------- */
SELECT 'gold.DimCliente'      AS Tabla, COUNT(*) AS Filas, SUM(1) AS Actuales FROM gold.DimCliente
UNION ALL
SELECT 'gold.DimClienteSCD2',  COUNT(*), SUM(CAST(EsActual  AS INT)) FROM gold.DimClienteSCD2
UNION ALL
SELECT 'gold.HistClienteSCD4', COUNT(*), SUM(CAST(EsVigente AS INT)) FROM gold.HistClienteSCD4
UNION ALL
SELECT 'gold.DimClienteSCD6',  COUNT(*), SUM(CAST(EsActual  AS INT)) FROM gold.DimClienteSCD6;

/* ---------------------------------------------------------------------
   V10. Bitacora de ejecucion (copiar a logs/ejecuciones.md)
   --------------------------------------------------------------------- */
SELECT LogEjecucionId, LoteCargaId, Capa, Paso, Filas, Mensaje, FechaRegistro
FROM etl.LogEjecucion
ORDER BY LogEjecucionId;
GO
