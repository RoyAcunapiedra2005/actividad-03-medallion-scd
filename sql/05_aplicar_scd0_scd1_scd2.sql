/* =====================================================================
   Script 05: Aplicar SCD0, SCD1 y SCD2 desde stage.Cliente
   ---------------------------------------------------------------------
   gold.usp_AplicarSCD0_SCD1_SCD2 @LoteCargaId
     Paso 1  Altas      : clientes nuevos -> gold.DimCliente
     Paso 2  SCD0       : fecha_registro diferente -> se REPORTA en
                          etl.AlertaCambioSCD0 y NO se sobrescribe
     Paso 3  SCD1       : nombre/correo diferentes -> UPDATE (sin historial)
     Paso 4  SCD2       : segmento diferente -> se cierra la version actual
                          (FechaFin, EsActual = 0) y se inserta una nueva
     Paso 5  SCD2 altas : version 1 para clientes nuevos
     Paso 6  SCD2 tipo1 : nombre actualizado sobre la fila actual
   Es idempotente: si se ejecuta otra vez con el mismo lote no hay
   diferencias y no se inserta nada.
   ===================================================================== */
USE Actividad03_MedallionSCD;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE gold.usp_AplicarSCD0_SCD1_SCD2
    @LoteCargaId INT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Altas INT = 0, @AlertasSCD0 INT = 0, @CambiosSCD1 INT = 0,
            @VersionesSCD2 INT = 0, @AltasSCD2 INT = 0, @NombreSCD2 INT = 0;

    IF NOT EXISTS (SELECT 1 FROM stage.Cliente WHERE LoteCargaId = @LoteCargaId)
        THROW 50020, N'No hay filas en stage.Cliente para el lote. Ejecute primero el script 03.', 1;

    IF etl.fn_LoteSuperado(@LoteCargaId) = 1
    BEGIN
        EXEC etl.usp_RegistrarLog @LoteCargaId, 'GOLD', N'SCD0/1/2 omitido: ya existe un lote posterior completado', 0, NULL;
        RETURN;
    END;

    BEGIN TRY
        BEGIN TRANSACTION;

        /* Paso 1. Altas en la dimension actual */
        INSERT INTO gold.DimCliente (
            IdCliente, FechaRegistro, Nombre, Correo, CiudadActual, CiudadAnterior, FechaCambioCiudad,
            SegmentoActual, FechaActualizacionOrigen, LoteCargaIdAlta, LoteCargaIdUltimoCambio)
        SELECT s.IdCliente, s.FechaRegistro, s.Nombre, s.Correo, s.Ciudad, NULL, NULL,
               s.Segmento, s.FechaActualizacion, @LoteCargaId, @LoteCargaId
        FROM stage.Cliente AS s
        WHERE s.LoteCargaId = @LoteCargaId
          AND NOT EXISTS (SELECT 1 FROM gold.DimCliente AS d WHERE d.IdCliente = s.IdCliente);
        SET @Altas = @@ROWCOUNT;

        /* Paso 2. SCD0: detectar y reportar, nunca actualizar */
        INSERT INTO etl.AlertaCambioSCD0 (LoteCargaId, IdCliente, Atributo, ValorGuardado, ValorRecibido)
        SELECT @LoteCargaId, d.IdCliente, 'fecha_registro',
               CONVERT(CHAR(10), d.FechaRegistro, 23), CONVERT(CHAR(10), s.FechaRegistro, 23)
        FROM stage.Cliente AS s
        INNER JOIN gold.DimCliente AS d ON d.IdCliente = s.IdCliente
        WHERE s.LoteCargaId = @LoteCargaId
          AND s.FechaRegistro <> d.FechaRegistro
          AND NOT EXISTS (SELECT 1 FROM etl.AlertaCambioSCD0 AS a
                          WHERE a.LoteCargaId = @LoteCargaId
                            AND a.IdCliente  = s.IdCliente
                            AND a.Atributo   = 'fecha_registro');
        SET @AlertasSCD0 = @@ROWCOUNT;

        /* Paso 3. SCD1: sobrescribir nombre y correo */
        UPDATE d
        SET d.Nombre                   = s.Nombre,
            d.Correo                   = s.Correo,
            d.FechaActualizacionOrigen = s.FechaActualizacion,
            d.LoteCargaIdUltimoCambio  = @LoteCargaId,
            d.FechaModificacionDW      = SYSDATETIME()
        FROM gold.DimCliente AS d
        INNER JOIN stage.Cliente AS s ON s.IdCliente = d.IdCliente
        WHERE s.LoteCargaId = @LoteCargaId
          AND (d.Nombre <> s.Nombre OR d.Correo <> s.Correo);
        SET @CambiosSCD1 = @@ROWCOUNT;

        /* Paso 4. SCD2: cambios de segmento */
        DECLARE @CambiosSegmento TABLE (
            IdCliente     INT PRIMARY KEY,
            Nombre        NVARCHAR(150),
            Segmento      NVARCHAR(30),
            FechaCambio   DATE,
            NuevaVersion  INT
        );

        INSERT INTO @CambiosSegmento (IdCliente, Nombre, Segmento, FechaCambio, NuevaVersion)
        SELECT s.IdCliente, s.Nombre, s.Segmento, s.FechaActualizacion, v.NumeroVersion + 1
        FROM stage.Cliente AS s
        INNER JOIN gold.DimClienteSCD2 AS v ON v.IdCliente = s.IdCliente AND v.EsActual = 1
        WHERE s.LoteCargaId = @LoteCargaId
          AND v.Segmento <> s.Segmento;

        -- 4a. Cerrar la version vigente
        UPDATE v
        SET v.FechaFin = c.FechaCambio,
            v.EsActual = 0
        FROM gold.DimClienteSCD2 AS v
        INNER JOIN @CambiosSegmento AS c ON c.IdCliente = v.IdCliente
        WHERE v.EsActual = 1;

        -- 4b. Insertar la nueva version vigente
        INSERT INTO gold.DimClienteSCD2 (IdCliente, Nombre, Segmento, FechaInicio, FechaFin, EsActual, NumeroVersion, LoteCargaId)
        SELECT c.IdCliente, c.Nombre, c.Segmento, c.FechaCambio, '9999-12-31', 1, c.NuevaVersion, @LoteCargaId
        FROM @CambiosSegmento AS c;
        SET @VersionesSCD2 = @@ROWCOUNT;

        /* Paso 5. SCD2: version 1 para clientes que no existen en la tabla */
        INSERT INTO gold.DimClienteSCD2 (IdCliente, Nombre, Segmento, FechaInicio, FechaFin, EsActual, NumeroVersion, LoteCargaId)
        SELECT s.IdCliente, s.Nombre, s.Segmento, s.FechaRegistro, '9999-12-31', 1, 1, @LoteCargaId
        FROM stage.Cliente AS s
        WHERE s.LoteCargaId = @LoteCargaId
          AND NOT EXISTS (SELECT 1 FROM gold.DimClienteSCD2 AS v WHERE v.IdCliente = s.IdCliente);
        SET @AltasSCD2 = @@ROWCOUNT;

        /* Paso 6. Nombre como tipo 1 sobre la fila actual (no genera version) */
        UPDATE v
        SET v.Nombre = s.Nombre
        FROM gold.DimClienteSCD2 AS v
        INNER JOIN stage.Cliente AS s ON s.IdCliente = v.IdCliente AND s.LoteCargaId = @LoteCargaId
        WHERE v.EsActual = 1
          AND v.Nombre <> s.Nombre;
        SET @NombreSCD2 = @@ROWCOUNT;

        UPDATE etl.LoteCarga SET AlertasSCD0 = ISNULL(AlertasSCD0, 0) + @AlertasSCD0
        WHERE LoteCargaId = @LoteCargaId;

        COMMIT TRANSACTION;

        EXEC etl.usp_RegistrarLog @LoteCargaId, 'GOLD', N'Altas en gold.DimCliente', @Altas, NULL;
        EXEC etl.usp_RegistrarLog @LoteCargaId, 'GOLD', N'SCD0 cambios detectados y no aplicados (fecha_registro)', @AlertasSCD0, NULL;
        EXEC etl.usp_RegistrarLog @LoteCargaId, 'GOLD', N'SCD1 filas sobrescritas (nombre/correo)', @CambiosSCD1, NULL;
        EXEC etl.usp_RegistrarLog @LoteCargaId, 'GOLD', N'SCD2 nuevas versiones por segmento', @VersionesSCD2, NULL;
        EXEC etl.usp_RegistrarLog @LoteCargaId, 'GOLD', N'SCD2 versiones iniciales (altas)', @AltasSCD2, NULL;
        EXEC etl.usp_RegistrarLog @LoteCargaId, 'GOLD', N'SCD2 nombre actualizado en fila actual', @NombreSCD2, NULL;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        DECLARE @Error NVARCHAR(4000) = ERROR_MESSAGE();
        UPDATE etl.LoteCarga SET Estado = 'ERROR', FechaFin = SYSDATETIME(), Mensaje = @Error
        WHERE LoteCargaId = @LoteCargaId;
        EXEC etl.usp_RegistrarLog @LoteCargaId, 'GOLD', N'ERROR en SCD0/SCD1/SCD2', NULL, @Error;
        THROW;
    END CATCH
END;
GO

/* Prueba individual (opcional):
   EXEC gold.usp_AplicarSCD0_SCD1_SCD2 @LoteCargaId = 1;
*/
