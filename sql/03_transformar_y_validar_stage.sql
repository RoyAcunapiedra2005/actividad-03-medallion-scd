/* =====================================================================
   Script 03: Transformacion y validacion Bronze -> Stage (capa Silver)
   ---------------------------------------------------------------------
   stage.usp_TransformarCliente @LoteCargaId
     1. Limpieza: quita espacios al inicio/fin, espacios dobles, TAB, CR/LF
        y BOM; correo en minusculas; segmento normalizado a catalogo.
     2. Tipado: id_cliente -> INT, fechas -> DATE (formato AAAA-MM-DD).
     3. Validaciones (una fila puede tener varios motivos):
          - id_cliente vacio o no entero positivo
          - nombre vacio
          - correo vacio o con formato invalido
          - ciudad vacia
          - segmento vacio o fuera del catalogo (Retail, PYME, Corporativo, Premium)
          - fecha_registro / fecha_actualizacion vacia o invalida
          - fecha_actualizacion anterior a fecha_registro
     4. Duplicados por id_cliente dentro del lote: se conserva la fila con
        fecha_actualizacion mas reciente (y, si empatan, la ultima del
        archivo). Las demas se rechazan con su motivo.
     5. Es re-ejecutable: borra y regenera Stage SOLO para ese lote.
   ===================================================================== */
USE Actividad03_MedallionSCD;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* Funcion de limpieza de texto reutilizable */
CREATE OR ALTER FUNCTION stage.fn_LimpiarTexto (@Texto NVARCHAR(500))
RETURNS NVARCHAR(500)
AS
BEGIN
    DECLARE @T NVARCHAR(500) = @Texto;
    SET @T = REPLACE(@T, NCHAR(65279), N'');  -- BOM UTF-8
    SET @T = REPLACE(@T, NCHAR(13), N'');     -- CR (archivos con fin de linea Windows)
    SET @T = REPLACE(@T, NCHAR(10), N'');     -- LF
    SET @T = REPLACE(@T, NCHAR(9),  N' ');    -- TAB
    SET @T = REPLACE(@T, NCHAR(160), N' ');   -- espacio no separable
    WHILE CHARINDEX(N'  ', @T) > 0
        SET @T = REPLACE(@T, N'  ', N' ');    -- espacios dobles -> uno
    SET @T = LTRIM(RTRIM(@T));
    RETURN NULLIF(@T, N'');
END;
GO

CREATE OR ALTER PROCEDURE stage.usp_TransformarCliente
    @LoteCargaId INT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Validas INT, @Rechazadas INT;

    IF NOT EXISTS (SELECT 1 FROM bronze.ClienteRaw WHERE LoteCargaId = @LoteCargaId)
        THROW 50010, N'No hay filas en bronze.ClienteRaw para el lote indicado.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        /* Re-ejecutable: se limpia solo el lote que se procesa */
        DELETE FROM stage.Cliente          WHERE LoteCargaId = @LoteCargaId;
        DELETE FROM stage.ClienteRechazado WHERE LoteCargaId = @LoteCargaId;

        /* 1 y 2. Limpieza y tipado */
        DROP TABLE IF EXISTS #Normalizado;

        SELECT
            r.ClienteRawId,
            r.NumeroFila,
            r.id_cliente          AS raw_id_cliente,
            r.nombre              AS raw_nombre,
            r.correo              AS raw_correo,
            r.ciudad              AS raw_ciudad,
            r.segmento            AS raw_segmento,
            r.fecha_registro      AS raw_fecha_registro,
            r.fecha_actualizacion AS raw_fecha_actualizacion,
            l.IdClienteTxt, l.SegmentoTxt, l.FechaRegistroTxt, l.FechaActualizacionTxt,
            t.IdCliente,
            l.Nombre,
            t.Correo,
            l.Ciudad,
            t.Segmento,
            t.FechaRegistro,
            t.FechaActualizacion,
            CAST(NULL AS NVARCHAR(1000)) AS MotivoRechazo
        INTO #Normalizado
        FROM bronze.ClienteRaw AS r
        CROSS APPLY (
            SELECT
                stage.fn_LimpiarTexto(r.id_cliente)          AS IdClienteTxt,
                stage.fn_LimpiarTexto(r.nombre)              AS Nombre,
                stage.fn_LimpiarTexto(r.correo)              AS CorreoTxt,
                stage.fn_LimpiarTexto(r.ciudad)              AS Ciudad,
                stage.fn_LimpiarTexto(r.segmento)            AS SegmentoTxt,
                stage.fn_LimpiarTexto(r.fecha_registro)      AS FechaRegistroTxt,
                stage.fn_LimpiarTexto(r.fecha_actualizacion) AS FechaActualizacionTxt
        ) AS l
        CROSS APPLY (
            SELECT
                TRY_CONVERT(INT, l.IdClienteTxt)                AS IdCliente,
                LOWER(l.CorreoTxt)                              AS Correo,
                CASE UPPER(l.SegmentoTxt)
                    WHEN N'RETAIL'      THEN N'Retail'
                    WHEN N'PYME'        THEN N'PYME'
                    WHEN N'CORPORATIVO' THEN N'Corporativo'
                    WHEN N'PREMIUM'     THEN N'Premium'
                END                                             AS Segmento,
                TRY_CONVERT(DATE, l.FechaRegistroTxt, 23)       AS FechaRegistro,
                TRY_CONVERT(DATE, l.FechaActualizacionTxt, 23)  AS FechaActualizacion
        ) AS t
        WHERE r.LoteCargaId = @LoteCargaId;

        /* 3. Reglas de validacion (CONCAT_WS ignora los NULL) */
        UPDATE #Normalizado
        SET MotivoRechazo = NULLIF(CONCAT_WS(N'; ',
                CASE WHEN IdClienteTxt IS NULL THEN N'id_cliente vacio'
                     WHEN IdCliente IS NULL OR IdCliente <= 0 THEN N'id_cliente no es un entero positivo' END,
                CASE WHEN Nombre IS NULL THEN N'nombre vacio' END,
                CASE WHEN Correo IS NULL THEN N'correo vacio'
                     WHEN Correo NOT LIKE N'%_@_%._%' OR Correo LIKE N'%@%@%' OR Correo LIKE N'% %'
                          THEN N'correo con formato invalido' END,
                CASE WHEN Ciudad IS NULL THEN N'ciudad vacia' END,
                CASE WHEN SegmentoTxt IS NULL THEN N'segmento vacio'
                     WHEN Segmento IS NULL THEN N'segmento fuera de catalogo (Retail, PYME, Corporativo, Premium)' END,
                CASE WHEN FechaRegistroTxt IS NULL THEN N'fecha_registro vacia'
                     WHEN FechaRegistro IS NULL THEN N'fecha_registro invalida (formato AAAA-MM-DD)' END,
                CASE WHEN FechaActualizacionTxt IS NULL THEN N'fecha_actualizacion vacia'
                     WHEN FechaActualizacion IS NULL THEN N'fecha_actualizacion invalida (formato AAAA-MM-DD)' END,
                CASE WHEN FechaRegistro IS NOT NULL AND FechaActualizacion IS NOT NULL
                          AND FechaActualizacion < FechaRegistro
                     THEN N'fecha_actualizacion anterior a fecha_registro' END
            ), N'');

        /* 4. Duplicados por id_cliente entre las filas validas */
        WITH Duplicados AS (
            SELECT ClienteRawId,
                   ROW_NUMBER() OVER (PARTITION BY IdCliente
                                      ORDER BY FechaActualizacion DESC, NumeroFila DESC) AS rn
            FROM #Normalizado
            WHERE MotivoRechazo IS NULL
        )
        UPDATE n
        SET MotivoRechazo = N'id_cliente duplicado en el lote; se conservo la fila con fecha_actualizacion mas reciente'
        FROM #Normalizado AS n
        INNER JOIN Duplicados AS d ON d.ClienteRawId = n.ClienteRawId
        WHERE d.rn > 1;

        /* 5a. Filas validas -> stage.Cliente */
        INSERT INTO stage.Cliente (
            LoteCargaId, IdCliente, Nombre, Correo, Ciudad, Segmento,
            FechaRegistro, FechaActualizacion, ClienteRawId)
        SELECT @LoteCargaId, IdCliente, Nombre, Correo, Ciudad, Segmento,
               FechaRegistro, FechaActualizacion, ClienteRawId
        FROM #Normalizado
        WHERE MotivoRechazo IS NULL;
        SET @Validas = @@ROWCOUNT;

        /* 5b. Filas rechazadas -> stage.ClienteRechazado (valores originales de Bronze) */
        INSERT INTO stage.ClienteRechazado (
            LoteCargaId, ClienteRawId, NumeroFila,
            id_cliente, nombre, correo, ciudad, segmento, fecha_registro, fecha_actualizacion,
            MotivoRechazo)
        SELECT @LoteCargaId, ClienteRawId, NumeroFila,
               raw_id_cliente, raw_nombre, raw_correo, raw_ciudad, raw_segmento,
               raw_fecha_registro, raw_fecha_actualizacion,
               MotivoRechazo
        FROM #Normalizado
        WHERE MotivoRechazo IS NOT NULL;
        SET @Rechazadas = @@ROWCOUNT;

        UPDATE etl.LoteCarga
        SET FilasStage      = @Validas,
            FilasRechazadas = @Rechazadas,
            Estado          = CASE WHEN Estado = 'COMPLETADO' THEN Estado ELSE 'SILVER_OK' END
        WHERE LoteCargaId = @LoteCargaId;

        COMMIT TRANSACTION;

        EXEC etl.usp_RegistrarLog @LoteCargaId, 'SILVER', N'Filas validas en stage.Cliente', @Validas, NULL;
        EXEC etl.usp_RegistrarLog @LoteCargaId, 'SILVER', N'Filas rechazadas en stage.ClienteRechazado', @Rechazadas, NULL;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        DECLARE @Error NVARCHAR(4000) = ERROR_MESSAGE();
        UPDATE etl.LoteCarga
        SET Estado = 'ERROR', FechaFin = SYSDATETIME(), Mensaje = @Error
        WHERE LoteCargaId = @LoteCargaId;
        EXEC etl.usp_RegistrarLog @LoteCargaId, 'SILVER', N'ERROR en transformacion', NULL, @Error;
        THROW;
    END CATCH
END;
GO

/* Prueba individual (opcional):
   EXEC stage.usp_TransformarCliente @LoteCargaId = 1;
   SELECT * FROM stage.Cliente          WHERE LoteCargaId = 1;
   SELECT * FROM stage.ClienteRechazado WHERE LoteCargaId = 1;
*/
