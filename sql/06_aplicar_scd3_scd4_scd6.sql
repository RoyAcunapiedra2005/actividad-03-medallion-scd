/* =====================================================================
   Script 06: Aplicar SCD3, SCD4 y SCD6 + orquestador del flujo completo
   ---------------------------------------------------------------------
   gold.usp_AplicarSCD3_SCD4_SCD6 @LoteCargaId
     SCD3 : ciudad -> CiudadAnterior = CiudadActual; CiudadActual = nueva
     SCD4 : gold.DimCliente guarda el estado actual (SegmentoActual) y
            gold.HistClienteSCD4 guarda una foto por cada cambio
     SCD6 : gold.DimClienteSCD6
              tipo 1 -> CiudadActual se sobrescribe en todas las filas
              tipo 3 -> CiudadAnterior guarda el valor previo
              tipo 2 -> cambio de segmento = nueva version con vigencia

   etl.usp_EjecutarCargaClientes @RutaArchivo
     Ejecuta Bronze -> Silver -> Gold para un archivo y deja los
     conteos del lote en etl.LoteCarga.
   ===================================================================== */
USE Actividad03_MedallionSCD;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE gold.usp_AplicarSCD3_SCD4_SCD6
    @LoteCargaId INT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @CambiosSCD3 INT = 0, @SegmentoActual INT = 0,
            @HistCambios INT = 0, @HistAltas INT = 0,
            @SCD6Ciudad INT = 0, @SCD6Versiones INT = 0, @SCD6Altas INT = 0, @SCD6Nombre INT = 0;

    IF NOT EXISTS (SELECT 1 FROM stage.Cliente WHERE LoteCargaId = @LoteCargaId)
        THROW 50030, N'No hay filas en stage.Cliente para el lote. Ejecute primero el script 03.', 1;

    IF EXISTS (SELECT 1 FROM stage.Cliente AS s
               WHERE s.LoteCargaId = @LoteCargaId
                 AND NOT EXISTS (SELECT 1 FROM gold.DimCliente AS d WHERE d.IdCliente = s.IdCliente))
        THROW 50031, N'Hay clientes del lote que no existen en gold.DimCliente. Ejecute primero gold.usp_AplicarSCD0_SCD1_SCD2.', 1;

    IF etl.fn_LoteSuperado(@LoteCargaId) = 1
    BEGIN
        EXEC etl.usp_RegistrarLog @LoteCargaId, 'GOLD', N'SCD3/4/6 omitido: ya existe un lote posterior completado', 0, NULL;
        RETURN;
    END;

    BEGIN TRY
        BEGIN TRANSACTION;

        /* =========================== SCD3 ===========================
           En un UPDATE, la parte derecha usa los valores ANTERIORES, por
           eso CiudadAnterior recibe la ciudad que estaba guardada. */
        UPDATE d
        SET d.CiudadAnterior           = d.CiudadActual,
            d.CiudadActual             = s.Ciudad,
            d.FechaCambioCiudad        = s.FechaActualizacion,
            d.FechaActualizacionOrigen = s.FechaActualizacion,
            d.LoteCargaIdUltimoCambio  = @LoteCargaId,
            d.FechaModificacionDW      = SYSDATETIME()
        FROM gold.DimCliente AS d
        INNER JOIN stage.Cliente AS s ON s.IdCliente = d.IdCliente
        WHERE s.LoteCargaId = @LoteCargaId
          AND d.CiudadActual <> s.Ciudad;
        SET @CambiosSCD3 = @@ROWCOUNT;

        /* =========================== SCD4 ===========================
           4a. Tabla actual: el segmento vigente se sobrescribe. */
        UPDATE d
        SET d.SegmentoActual           = s.Segmento,
            d.FechaActualizacionOrigen = s.FechaActualizacion,
            d.LoteCargaIdUltimoCambio  = @LoteCargaId,
            d.FechaModificacionDW      = SYSDATETIME()
        FROM gold.DimCliente AS d
        INNER JOIN stage.Cliente AS s ON s.IdCliente = d.IdCliente
        WHERE s.LoteCargaId = @LoteCargaId
          AND d.SegmentoActual <> s.Segmento;
        SET @SegmentoActual = @@ROWCOUNT;

        /* 4b. Tabla historica separada: comparar contra la foto vigente */
        DECLARE @CambiosHist TABLE (
            IdCliente   INT PRIMARY KEY,
            Atributos   NVARCHAR(200),
            FechaCambio DATE
        );

        INSERT INTO @CambiosHist (IdCliente, Atributos, FechaCambio)
        SELECT s.IdCliente,
               CONCAT_WS(N', ',
                   CASE WHEN h.Nombre   <> s.Nombre   THEN N'nombre'   END,
                   CASE WHEN h.Correo   <> s.Correo   THEN N'correo'   END,
                   CASE WHEN h.Ciudad   <> s.Ciudad   THEN N'ciudad'   END,
                   CASE WHEN h.Segmento <> s.Segmento THEN N'segmento' END),
               s.FechaActualizacion
        FROM stage.Cliente AS s
        INNER JOIN gold.HistClienteSCD4 AS h ON h.IdCliente = s.IdCliente AND h.EsVigente = 1
        WHERE s.LoteCargaId = @LoteCargaId
          AND (h.Nombre <> s.Nombre OR h.Correo <> s.Correo
               OR h.Ciudad <> s.Ciudad OR h.Segmento <> s.Segmento);

        UPDATE h
        SET h.VigenteHasta = c.FechaCambio,
            h.EsVigente    = 0
        FROM gold.HistClienteSCD4 AS h
        INNER JOIN @CambiosHist AS c ON c.IdCliente = h.IdCliente
        WHERE h.EsVigente = 1;

        INSERT INTO gold.HistClienteSCD4 (
            ClienteKey, IdCliente, Nombre, Correo, Ciudad, Segmento,
            VigenteDesde, VigenteHasta, EsVigente, TipoMovimiento, AtributosCambiados, LoteCargaId)
        SELECT d.ClienteKey, s.IdCliente, s.Nombre, s.Correo, s.Ciudad, s.Segmento,
               c.FechaCambio, '9999-12-31', 1, 'CAMBIO', c.Atributos, @LoteCargaId
        FROM @CambiosHist AS c
        INNER JOIN stage.Cliente  AS s ON s.IdCliente = c.IdCliente AND s.LoteCargaId = @LoteCargaId
        INNER JOIN gold.DimCliente AS d ON d.IdCliente = c.IdCliente;
        SET @HistCambios = @@ROWCOUNT;

        -- Foto inicial de los clientes que aun no tienen historial
        INSERT INTO gold.HistClienteSCD4 (
            ClienteKey, IdCliente, Nombre, Correo, Ciudad, Segmento,
            VigenteDesde, VigenteHasta, EsVigente, TipoMovimiento, AtributosCambiados, LoteCargaId)
        SELECT d.ClienteKey, s.IdCliente, s.Nombre, s.Correo, s.Ciudad, s.Segmento,
               s.FechaRegistro, '9999-12-31', 1, 'ALTA', NULL, @LoteCargaId
        FROM stage.Cliente AS s
        INNER JOIN gold.DimCliente AS d ON d.IdCliente = s.IdCliente
        WHERE s.LoteCargaId = @LoteCargaId
          AND NOT EXISTS (SELECT 1 FROM gold.HistClienteSCD4 AS h WHERE h.IdCliente = s.IdCliente);
        SET @HistAltas = @@ROWCOUNT;

        /* =========================== SCD6 ===========================
           6a. Tipo 1 + tipo 3 sobre la ciudad (todas las filas del cliente) */
        DECLARE @CambioCiudad TABLE (
            IdCliente    INT PRIMARY KEY,
            CiudadNueva  NVARCHAR(100),
            CiudadPrevia NVARCHAR(100)
        );

        INSERT INTO @CambioCiudad (IdCliente, CiudadNueva, CiudadPrevia)
        SELECT s.IdCliente, s.Ciudad, v.CiudadActual
        FROM stage.Cliente AS s
        INNER JOIN gold.DimClienteSCD6 AS v ON v.IdCliente = s.IdCliente AND v.EsActual = 1
        WHERE s.LoteCargaId = @LoteCargaId
          AND v.CiudadActual <> s.Ciudad;

        UPDATE v
        SET v.CiudadActual   = c.CiudadNueva,
            v.CiudadAnterior = c.CiudadPrevia
        FROM gold.DimClienteSCD6 AS v
        INNER JOIN @CambioCiudad AS c ON c.IdCliente = v.IdCliente;
        SET @SCD6Ciudad = (SELECT COUNT(*) FROM @CambioCiudad);

        /* 6b. Tipo 2 sobre el segmento */
        DECLARE @CambioSegmento6 TABLE (
            IdCliente      INT PRIMARY KEY,
            Nombre         NVARCHAR(150),
            Segmento       NVARCHAR(30),
            Ciudad         NVARCHAR(100),
            CiudadAnterior NVARCHAR(100),
            FechaCambio    DATE,
            NuevaVersion   INT
        );

        INSERT INTO @CambioSegmento6 (IdCliente, Nombre, Segmento, Ciudad, CiudadAnterior, FechaCambio, NuevaVersion)
        SELECT s.IdCliente, s.Nombre, s.Segmento, s.Ciudad, v.CiudadAnterior, s.FechaActualizacion, v.NumeroVersion + 1
        FROM stage.Cliente AS s
        INNER JOIN gold.DimClienteSCD6 AS v ON v.IdCliente = s.IdCliente AND v.EsActual = 1
        WHERE s.LoteCargaId = @LoteCargaId
          AND v.Segmento <> s.Segmento;

        UPDATE v
        SET v.FechaFin = c.FechaCambio,
            v.EsActual = 0
        FROM gold.DimClienteSCD6 AS v
        INNER JOIN @CambioSegmento6 AS c ON c.IdCliente = v.IdCliente
        WHERE v.EsActual = 1;

        INSERT INTO gold.DimClienteSCD6 (
            IdCliente, Nombre, Segmento, CiudadHistorica, CiudadActual, CiudadAnterior,
            FechaInicio, FechaFin, EsActual, NumeroVersion, LoteCargaId)
        SELECT c.IdCliente, c.Nombre, c.Segmento, c.Ciudad, c.Ciudad, c.CiudadAnterior,
               c.FechaCambio, '9999-12-31', 1, c.NuevaVersion, @LoteCargaId
        FROM @CambioSegmento6 AS c;
        SET @SCD6Versiones = @@ROWCOUNT;

        /* 6c. Altas (version 1) */
        INSERT INTO gold.DimClienteSCD6 (
            IdCliente, Nombre, Segmento, CiudadHistorica, CiudadActual, CiudadAnterior,
            FechaInicio, FechaFin, EsActual, NumeroVersion, LoteCargaId)
        SELECT s.IdCliente, s.Nombre, s.Segmento, s.Ciudad, s.Ciudad, NULL,
               s.FechaRegistro, '9999-12-31', 1, 1, @LoteCargaId
        FROM stage.Cliente AS s
        WHERE s.LoteCargaId = @LoteCargaId
          AND NOT EXISTS (SELECT 1 FROM gold.DimClienteSCD6 AS v WHERE v.IdCliente = s.IdCliente);
        SET @SCD6Altas = @@ROWCOUNT;

        /* 6d. Nombre como tipo 1 en todas las filas del cliente */
        UPDATE v
        SET v.Nombre = s.Nombre
        FROM gold.DimClienteSCD6 AS v
        INNER JOIN stage.Cliente AS s ON s.IdCliente = v.IdCliente AND s.LoteCargaId = @LoteCargaId
        WHERE v.Nombre <> s.Nombre;
        SET @SCD6Nombre = @@ROWCOUNT;

        COMMIT TRANSACTION;

        EXEC etl.usp_RegistrarLog @LoteCargaId, 'GOLD', N'SCD3 cambios de ciudad (actual/anterior)', @CambiosSCD3, NULL;
        EXEC etl.usp_RegistrarLog @LoteCargaId, 'GOLD', N'SCD4 segmento actualizado en tabla actual', @SegmentoActual, NULL;
        EXEC etl.usp_RegistrarLog @LoteCargaId, 'GOLD', N'SCD4 fotos nuevas por cambio en historial', @HistCambios, NULL;
        EXEC etl.usp_RegistrarLog @LoteCargaId, 'GOLD', N'SCD4 fotos iniciales (altas) en historial', @HistAltas, NULL;
        EXEC etl.usp_RegistrarLog @LoteCargaId, 'GOLD', N'SCD6 clientes con ciudad actual/anterior actualizada', @SCD6Ciudad, NULL;
        EXEC etl.usp_RegistrarLog @LoteCargaId, 'GOLD', N'SCD6 nuevas versiones por segmento', @SCD6Versiones, NULL;
        EXEC etl.usp_RegistrarLog @LoteCargaId, 'GOLD', N'SCD6 versiones iniciales (altas)', @SCD6Altas, NULL;
        EXEC etl.usp_RegistrarLog @LoteCargaId, 'GOLD', N'SCD6 filas con nombre sobrescrito', @SCD6Nombre, NULL;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        DECLARE @Error NVARCHAR(4000) = ERROR_MESSAGE();
        UPDATE etl.LoteCarga SET Estado = 'ERROR', FechaFin = SYSDATETIME(), Mensaje = @Error
        WHERE LoteCargaId = @LoteCargaId;
        EXEC etl.usp_RegistrarLog @LoteCargaId, 'GOLD', N'ERROR en SCD3/SCD4/SCD6', NULL, @Error;
        THROW;
    END CATCH
END;
GO

/* =====================================================================
   ORQUESTADOR: un archivo completo Bronze -> Silver -> Gold
   ===================================================================== */
CREATE OR ALTER PROCEDURE etl.usp_EjecutarCargaClientes
    @RutaArchivo NVARCHAR(500)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Lote INT, @EraCompletado BIT = 0,
            @Nuevos INT = 0, @Modificados INT = 0, @SinCambio INT = 0;

    /* 1. Bronze (si el archivo ya se cargo, devuelve el mismo lote) */
    EXEC bronze.usp_CargarClienteRaw @RutaArchivo = @RutaArchivo, @LoteCargaId = @Lote OUTPUT;

    IF EXISTS (SELECT 1 FROM etl.LoteCarga WHERE LoteCargaId = @Lote AND Estado = 'COMPLETADO')
        SET @EraCompletado = 1;

    /* 2. Silver */
    EXEC stage.usp_TransformarCliente @LoteCargaId = @Lote;

    /* 3. Gold: no aplicar un lote viejo encima de uno mas nuevo */
    IF etl.fn_LoteSuperado(@Lote) = 1
    BEGIN
        EXEC etl.usp_RegistrarLog @Lote, 'ETL', N'Gold no se reprocesa: hay un lote posterior completado', 0, NULL;
        SELECT * FROM etl.LoteCarga WHERE LoteCargaId = @Lote;
        RETURN;
    END;

    /* Clasificacion ANTES de aplicar cambios (fecha_registro no cuenta:
       es SCD0 y se reporta aparte como alerta) */
    SELECT
        @Nuevos      = SUM(CASE WHEN d.IdCliente IS NULL THEN 1 ELSE 0 END),
        @Modificados = SUM(CASE WHEN d.IdCliente IS NOT NULL
                                 AND (d.Nombre <> s.Nombre OR d.Correo <> s.Correo
                                      OR d.CiudadActual <> s.Ciudad OR d.SegmentoActual <> s.Segmento)
                                THEN 1 ELSE 0 END),
        @SinCambio   = SUM(CASE WHEN d.IdCliente IS NOT NULL
                                 AND d.Nombre = s.Nombre AND d.Correo = s.Correo
                                 AND d.CiudadActual = s.Ciudad AND d.SegmentoActual = s.Segmento
                                THEN 1 ELSE 0 END)
    FROM stage.Cliente AS s
    LEFT JOIN gold.DimCliente AS d ON d.IdCliente = s.IdCliente
    WHERE s.LoteCargaId = @Lote;

    EXEC gold.usp_AplicarSCD0_SCD1_SCD2 @LoteCargaId = @Lote;
    EXEC gold.usp_AplicarSCD3_SCD4_SCD6 @LoteCargaId = @Lote;

    IF @EraCompletado = 1
    BEGIN
        -- Reproceso: se conservan los conteos originales del lote
        UPDATE etl.LoteCarga SET Estado = 'COMPLETADO' WHERE LoteCargaId = @Lote;
        DECLARE @MsgRep NVARCHAR(400) = CONCAT(N'REPROCESO -> nuevos: ', @Nuevos,
                                              N', modificados: ', @Modificados,
                                              N', sin cambio: ', @SinCambio);
        EXEC etl.usp_RegistrarLog @Lote, 'ETL', N'Reproceso del lote (no debe generar cambios)', 0, @MsgRep;
    END
    ELSE
    BEGIN
        UPDATE etl.LoteCarga
        SET Estado               = 'COMPLETADO',
            FechaFin             = SYSDATETIME(),
            FilasNuevasGold      = @Nuevos,
            FilasModificadasGold = @Modificados,
            FilasSinCambioGold   = @SinCambio,
            AlertasSCD0          = ISNULL(AlertasSCD0, 0),
            Mensaje              = N'Carga completada'
        WHERE LoteCargaId = @Lote;
        EXEC etl.usp_RegistrarLog @Lote, 'ETL', N'Lote completado', NULL, NULL;
    END;

    SELECT LoteCargaId, ArchivoOrigen, Estado, FilasBronze, FilasStage, FilasRechazadas,
           FilasNuevasGold, FilasModificadasGold, FilasSinCambioGold, AlertasSCD0, FechaInicio, FechaFin
    FROM etl.LoteCarga
    WHERE LoteCargaId = @Lote;
END;
GO

/* =====================================================================
   EJECUCION (cambiar la ruta por la carpeta donde estan los CSV)
   ---------------------------------------------------------------------
   -- Carga inicial
   EXEC etl.usp_EjecutarCargaClientes
        @RutaArchivo = N'C:\SQLData\actividad03\clientes_lote_inicial.csv';

   -- Carga posterior
   EXEC etl.usp_EjecutarCargaClientes
        @RutaArchivo = N'C:\SQLData\actividad03\clientes_lote_posterior.csv';

   -- Prueba de reproceso (NO debe duplicar nada)
   EXEC etl.usp_EjecutarCargaClientes
        @RutaArchivo = N'C:\SQLData\actividad03\clientes_lote_posterior.csv';
   ===================================================================== */
