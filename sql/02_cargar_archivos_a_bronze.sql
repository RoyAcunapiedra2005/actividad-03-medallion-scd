/* =====================================================================
   Script 02: Ingesta de archivos CSV a Bronze
   ---------------------------------------------------------------------
   Procedimiento bronze.usp_CargarClienteRaw
     - Crea un lote en etl.LoteCarga (archivo, fecha/hora, estado).
     - Carga el CSV con BULK INSERT a bronze.ClienteLanding.
     - Copia las filas a bronze.ClienteRaw con LoteCargaId, ArchivoOrigen
       y FechaIngesta. No modifica ningun lote anterior.
     - Si el mismo archivo ya fue ingerido con exito, NO lo vuelve a
       insertar: devuelve el lote existente (evita duplicados al reprocesar).
   No se aplican reglas SCD en esta capa.

   IMPORTANTE: la ruta debe ser visible para el SERVICIO de SQL Server
   (no solo para tu usuario). Si da error de acceso, copia los CSV a una
   carpeta como C:\SQLData\actividad03\ y dale permiso de lectura.
   ===================================================================== */
USE Actividad03_MedallionSCD;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE bronze.usp_CargarClienteRaw
    @RutaArchivo NVARCHAR(500),
    @LoteCargaId INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Ruta    NVARCHAR(500) = REPLACE(@RutaArchivo, N'/', N'\');
    DECLARE @Archivo NVARCHAR(260) = RIGHT(@Ruta, CHARINDEX(N'\', REVERSE(N'\' + @Ruta)) - 1);
    DECLARE @Filas   INT;
    DECLARE @Ahora   DATETIME2(0);
    DECLARE @Sql     NVARCHAR(MAX);

    SET @LoteCargaId = NULL;

    /* 1. Control de reproceso: el archivo ya fue ingerido? */
    SELECT TOP (1) @LoteCargaId = LoteCargaId
    FROM etl.LoteCarga
    WHERE ArchivoOrigen = @Archivo
      AND Estado <> 'ERROR'
      AND FilasBronze IS NOT NULL
    ORDER BY LoteCargaId;

    IF @LoteCargaId IS NOT NULL
    BEGIN
        EXEC etl.usp_RegistrarLog @LoteCargaId, 'BRONZE', N'Archivo ya ingerido: no se duplica Bronze', 0,
             N'Se reutiliza el lote existente para reprocesar Silver/Gold.';
        RETURN;
    END;

    /* 2. Registrar el lote */
    INSERT INTO etl.LoteCarga (ArchivoOrigen, RutaArchivo) VALUES (@Archivo, @Ruta);
    SET @LoteCargaId = CAST(SCOPE_IDENTITY() AS INT);

    BEGIN TRY
        /* 3. Aterrizaje del archivo (texto plano, UTF-8) */
        TRUNCATE TABLE bronze.ClienteLanding;

        SET @Sql = N'BULK INSERT bronze.vw_ClienteLanding
                     FROM ''' + REPLACE(@Ruta, N'''', N'''''') + N'''
                     WITH (
                         FIRSTROW        = 2,          -- salta encabezado
                         FIELDTERMINATOR = '','',
                         ROWTERMINATOR   = ''0x0a'',   -- LF (el CR, si viene, se limpia en Silver)
                         CODEPAGE        = ''65001'',  -- UTF-8 (tildes: San Jose, Limon)
                         TABLOCK
                     );';
        EXEC sys.sp_executesql @Sql;

        /* 4. Copia cruda permanente con metadatos del lote */
        SET @Ahora = SYSDATETIME();

        INSERT INTO bronze.ClienteRaw (
            LoteCargaId, ArchivoOrigen, FechaIngesta, NumeroFila,
            id_cliente, nombre, correo, ciudad, segmento, fecha_registro, fecha_actualizacion)
        SELECT
            @LoteCargaId, @Archivo, @Ahora, NumeroFila,
            id_cliente, nombre, correo, ciudad, segmento, fecha_registro, fecha_actualizacion
        FROM bronze.ClienteLanding;

        SET @Filas = @@ROWCOUNT;

        UPDATE etl.LoteCarga
        SET Estado = 'BRONZE_OK', FilasBronze = @Filas
        WHERE LoteCargaId = @LoteCargaId;

        EXEC etl.usp_RegistrarLog @LoteCargaId, 'BRONZE', N'Ingesta de archivo a bronze.ClienteRaw', @Filas, @Archivo;
    END TRY
    BEGIN CATCH
        DECLARE @Error NVARCHAR(4000) = ERROR_MESSAGE();
        UPDATE etl.LoteCarga
        SET Estado = 'ERROR', FechaFin = SYSDATETIME(), Mensaje = @Error
        WHERE LoteCargaId = @LoteCargaId;
        EXEC etl.usp_RegistrarLog @LoteCargaId, 'BRONZE', N'ERROR en ingesta', NULL, @Error;
        THROW;
    END CATCH
END;
GO

/* ---------------------------------------------------------------------
   Prueba individual (opcional). Normalmente se ejecuta todo el flujo con
   etl.usp_EjecutarCargaClientes (script 06).

   DECLARE @Lote INT;
   EXEC bronze.usp_CargarClienteRaw
        @RutaArchivo = N'C:\SQLData\actividad03\clientes_lote_inicial.csv',
        @LoteCargaId = @Lote OUTPUT;
   SELECT @Lote AS LoteCreado;
   SELECT * FROM bronze.ClienteRaw WHERE LoteCargaId = @Lote ORDER BY NumeroFila;
   --------------------------------------------------------------------- */
