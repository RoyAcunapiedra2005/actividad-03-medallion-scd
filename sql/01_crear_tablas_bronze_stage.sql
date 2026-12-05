/* =====================================================================
   Script 01: Tablas de control (etl), Bronze y Stage (Silver)
   ===================================================================== */
USE Actividad03_MedallionSCD;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* ---------------------------------------------------------------------
   CONTROL: etl.LoteCarga
   Un registro por archivo recibido. Guarda estado y conteos por capa.
   --------------------------------------------------------------------- */
DROP TABLE IF EXISTS stage.ClienteRechazado;
DROP TABLE IF EXISTS stage.Cliente;
DROP TABLE IF EXISTS bronze.ClienteRaw;
DROP VIEW  IF EXISTS bronze.vw_ClienteLanding;
DROP TABLE IF EXISTS bronze.ClienteLanding;
DROP TABLE IF EXISTS etl.LogEjecucion;
DROP TABLE IF EXISTS etl.LoteCarga;
GO

CREATE TABLE etl.LoteCarga (
    LoteCargaId           INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_LoteCarga PRIMARY KEY,
    ArchivoOrigen         NVARCHAR(260) NOT NULL,
    RutaArchivo           NVARCHAR(500) NULL,
    FechaInicio           DATETIME2(0)  NOT NULL CONSTRAINT DF_LoteCarga_FechaInicio DEFAULT SYSDATETIME(),
    FechaFin              DATETIME2(0)  NULL,
    Estado                VARCHAR(20)   NOT NULL CONSTRAINT DF_LoteCarga_Estado DEFAULT 'INICIADO',
    FilasBronze           INT NULL,     -- filas leidas del archivo
    FilasStage            INT NULL,     -- filas validas en Silver
    FilasRechazadas       INT NULL,     -- filas rechazadas en Silver
    FilasNuevasGold       INT NULL,     -- clientes nuevos en Gold
    FilasModificadasGold  INT NULL,     -- clientes con cambios aplicados en Gold
    FilasSinCambioGold    INT NULL,     -- clientes recibidos sin cambios
    AlertasSCD0           INT NULL,     -- intentos de cambio en atributos SCD0
    Mensaje               NVARCHAR(4000) NULL,
    CONSTRAINT CK_LoteCarga_Estado CHECK (Estado IN ('INICIADO','BRONZE_OK','SILVER_OK','COMPLETADO','ERROR'))
);
GO

/* Bitacora detallada: una fila por paso ejecutado (incluye reprocesos). */
CREATE TABLE etl.LogEjecucion (
    LogEjecucionId  INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_LogEjecucion PRIMARY KEY,
    LoteCargaId     INT NULL CONSTRAINT FK_LogEjecucion_Lote REFERENCES etl.LoteCarga (LoteCargaId),
    Capa            VARCHAR(10)    NOT NULL,      -- BRONZE / SILVER / GOLD / ETL
    Paso            NVARCHAR(150)  NOT NULL,
    Filas           INT NULL,
    Mensaje         NVARCHAR(4000) NULL,
    FechaRegistro   DATETIME2(0)   NOT NULL CONSTRAINT DF_LogEjecucion_Fecha DEFAULT SYSDATETIME()
);
GO

CREATE OR ALTER PROCEDURE etl.usp_RegistrarLog
    @LoteCargaId INT,
    @Capa        VARCHAR(10),
    @Paso        NVARCHAR(150),
    @Filas       INT = NULL,
    @Mensaje     NVARCHAR(4000) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO etl.LogEjecucion (LoteCargaId, Capa, Paso, Filas, Mensaje)
    VALUES (@LoteCargaId, @Capa, @Paso, @Filas, @Mensaje);
    PRINT CONCAT('[', @Capa, '] ', @Paso, ' | filas: ', COALESCE(CAST(@Filas AS VARCHAR(12)), '-'),
                 CASE WHEN @Mensaje IS NULL THEN '' ELSE ' | ' + @Mensaje END);
END;
GO

/* ---------------------------------------------------------------------
   BRONZE
   bronze.ClienteLanding: area de aterrizaje temporal para BULK INSERT.
       Se vacia en cada ingesta. La columna NumeroFila (IDENTITY) guarda
       el numero de fila del archivo (1 = primera fila de datos).
   bronze.vw_ClienteLanding: vista con solo las 7 columnas del CSV para
       que BULK INSERT mapee columna por columna.
   bronze.ClienteRaw: copia cruda permanente. Todo es texto, NO se limpia
       nada y NUNCA se actualizan lotes anteriores (solo INSERT).
   --------------------------------------------------------------------- */
CREATE TABLE bronze.ClienteLanding (
    NumeroFila          INT IDENTITY(1,1) NOT NULL,
    id_cliente          NVARCHAR(500) NULL,
    nombre              NVARCHAR(500) NULL,
    correo              NVARCHAR(500) NULL,
    ciudad              NVARCHAR(500) NULL,
    segmento            NVARCHAR(500) NULL,
    fecha_registro      NVARCHAR(500) NULL,
    fecha_actualizacion NVARCHAR(500) NULL
);
GO

CREATE VIEW bronze.vw_ClienteLanding
AS
SELECT id_cliente, nombre, correo, ciudad, segmento, fecha_registro, fecha_actualizacion
FROM bronze.ClienteLanding;
GO

CREATE TABLE bronze.ClienteRaw (
    ClienteRawId        BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_ClienteRaw PRIMARY KEY,
    LoteCargaId         INT           NOT NULL CONSTRAINT FK_ClienteRaw_Lote REFERENCES etl.LoteCarga (LoteCargaId),
    ArchivoOrigen       NVARCHAR(260) NOT NULL,
    FechaIngesta        DATETIME2(0)  NOT NULL,
    NumeroFila          INT           NOT NULL,
    id_cliente          NVARCHAR(500) NULL,
    nombre              NVARCHAR(500) NULL,
    correo              NVARCHAR(500) NULL,
    ciudad              NVARCHAR(500) NULL,
    segmento            NVARCHAR(500) NULL,
    fecha_registro      NVARCHAR(500) NULL,
    fecha_actualizacion NVARCHAR(500) NULL
);
GO
CREATE INDEX IX_ClienteRaw_Lote ON bronze.ClienteRaw (LoteCargaId);
GO

/* ---------------------------------------------------------------------
   STAGE (Silver)
   stage.Cliente: una fila valida por id_cliente y por lote, ya tipada.
   stage.ClienteRechazado: fila original + motivo del rechazo.
   --------------------------------------------------------------------- */
CREATE TABLE stage.Cliente (
    LoteCargaId         INT           NOT NULL CONSTRAINT FK_StageCliente_Lote REFERENCES etl.LoteCarga (LoteCargaId),
    IdCliente           INT           NOT NULL,
    Nombre              NVARCHAR(150) NOT NULL,
    Correo              NVARCHAR(150) NOT NULL,
    Ciudad              NVARCHAR(100) NOT NULL,
    Segmento            NVARCHAR(30)  NOT NULL,
    FechaRegistro       DATE          NOT NULL,
    FechaActualizacion  DATE          NOT NULL,
    ClienteRawId        BIGINT        NOT NULL,   -- trazabilidad hacia Bronze
    FechaProceso        DATETIME2(0)  NOT NULL CONSTRAINT DF_StageCliente_Fecha DEFAULT SYSDATETIME(),
    CONSTRAINT PK_StageCliente PRIMARY KEY (LoteCargaId, IdCliente)
);
GO

CREATE TABLE stage.ClienteRechazado (
    ClienteRechazadoId  INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_ClienteRechazado PRIMARY KEY,
    LoteCargaId         INT            NOT NULL CONSTRAINT FK_ClienteRechazado_Lote REFERENCES etl.LoteCarga (LoteCargaId),
    ClienteRawId        BIGINT         NOT NULL,
    NumeroFila          INT            NOT NULL,
    id_cliente          NVARCHAR(500)  NULL,
    nombre              NVARCHAR(500)  NULL,
    correo              NVARCHAR(500)  NULL,
    ciudad              NVARCHAR(500)  NULL,
    segmento            NVARCHAR(500)  NULL,
    fecha_registro      NVARCHAR(500)  NULL,
    fecha_actualizacion NVARCHAR(500)  NULL,
    MotivoRechazo       NVARCHAR(1000) NOT NULL,
    FechaRechazo        DATETIME2(0)   NOT NULL CONSTRAINT DF_ClienteRechazado_Fecha DEFAULT SYSDATETIME()
);
GO

PRINT 'Tablas de control, Bronze y Stage creadas.';
GO
