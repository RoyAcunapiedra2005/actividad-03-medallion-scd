/* =====================================================================
   Script 04: Modelo Gold (dimensiones SCD)
   ---------------------------------------------------------------------
   Asignacion de atributos (ver docs/reglas-scd.md):
     fecha_registro -> SCD0 (no cambia; un cambio recibido se reporta)
     nombre, correo -> SCD1 (se sobrescribe)
     segmento       -> SCD2 (nueva version con vigencia)
     ciudad         -> SCD3 (ciudad actual + ciudad anterior)
     SCD4           -> gold.DimCliente (estado actual) + gold.HistClienteSCD4
     SCD6           -> gold.DimClienteSCD6 (tipo 2 por segmento, ciudad
                       actual tipo 1 y ciudad anterior tipo 3)

   Vigencias: intervalo [FechaInicio, FechaFin). La fila vigente usa
   FechaFin = '9999-12-31' y EsActual = 1. Un indice unico filtrado
   garantiza UNA sola fila actual por cliente.
   ===================================================================== */
USE Actividad03_MedallionSCD;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

DROP TABLE IF EXISTS gold.HistClienteSCD4;
DROP TABLE IF EXISTS gold.DimClienteSCD6;
DROP TABLE IF EXISTS gold.DimClienteSCD2;
DROP TABLE IF EXISTS gold.DimCliente;
DROP TABLE IF EXISTS etl.AlertaCambioSCD0;
GO

/* ---------------------------------------------------------------------
   gold.DimCliente  -> dimension ACTUAL (una fila por cliente)
   Demuestra SCD0, SCD1, SCD3 y es la tabla "actual" de SCD4.
   --------------------------------------------------------------------- */
CREATE TABLE gold.DimCliente (
    ClienteKey               INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_DimCliente PRIMARY KEY,
    IdCliente                INT           NOT NULL CONSTRAINT UQ_DimCliente_IdCliente UNIQUE, -- clave de negocio
    FechaRegistro            DATE          NOT NULL,  -- SCD0
    Nombre                   NVARCHAR(150) NOT NULL,  -- SCD1
    Correo                   NVARCHAR(150) NOT NULL,  -- SCD1
    CiudadActual             NVARCHAR(100) NOT NULL,  -- SCD3
    CiudadAnterior           NVARCHAR(100) NULL,      -- SCD3
    FechaCambioCiudad        DATE          NULL,      -- SCD3
    SegmentoActual           NVARCHAR(30)  NOT NULL,  -- valor actual (parte actual de SCD4)
    FechaActualizacionOrigen DATE          NOT NULL,
    LoteCargaIdAlta          INT           NOT NULL,
    LoteCargaIdUltimoCambio  INT           NOT NULL,
    FechaAltaDW              DATETIME2(0)  NOT NULL CONSTRAINT DF_DimCliente_Alta DEFAULT SYSDATETIME(),
    FechaModificacionDW      DATETIME2(0)  NULL
);
GO

/* ---------------------------------------------------------------------
   gold.DimClienteSCD2 -> historial tipo 2 por SEGMENTO
   Clave sustituta ClienteSK, clave de negocio IdCliente, vigencias.
   El nombre se trata como tipo 1 sobre la fila actual.
   --------------------------------------------------------------------- */
CREATE TABLE gold.DimClienteSCD2 (
    ClienteSK      INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_DimClienteSCD2 PRIMARY KEY,
    IdCliente      INT           NOT NULL,
    Nombre         NVARCHAR(150) NOT NULL,
    Segmento       NVARCHAR(30)  NOT NULL,
    FechaInicio    DATE          NOT NULL,
    FechaFin       DATE          NOT NULL CONSTRAINT DF_SCD2_FechaFin DEFAULT ('9999-12-31'),
    EsActual       BIT           NOT NULL CONSTRAINT DF_SCD2_EsActual DEFAULT (1),
    NumeroVersion  INT           NOT NULL,
    LoteCargaId    INT           NOT NULL,
    FechaCargaDW   DATETIME2(0)  NOT NULL CONSTRAINT DF_SCD2_Carga DEFAULT SYSDATETIME()
);
GO
CREATE UNIQUE INDEX UX_DimClienteSCD2_Actual ON gold.DimClienteSCD2 (IdCliente) WHERE EsActual = 1;
CREATE UNIQUE INDEX UX_DimClienteSCD2_Version ON gold.DimClienteSCD2 (IdCliente, NumeroVersion);
GO

/* ---------------------------------------------------------------------
   gold.HistClienteSCD4 -> tabla historica SEPARADA (SCD4)
   Cada fila es una "foto" del cliente. La fila vigente coincide con
   gold.DimCliente; las anteriores quedan cerradas con VigenteHasta.
   --------------------------------------------------------------------- */
CREATE TABLE gold.HistClienteSCD4 (
    HistClienteId       INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_HistClienteSCD4 PRIMARY KEY,
    ClienteKey          INT           NOT NULL CONSTRAINT FK_HistSCD4_DimCliente REFERENCES gold.DimCliente (ClienteKey),
    IdCliente           INT           NOT NULL,
    Nombre              NVARCHAR(150) NOT NULL,
    Correo              NVARCHAR(150) NOT NULL,
    Ciudad              NVARCHAR(100) NOT NULL,
    Segmento            NVARCHAR(30)  NOT NULL,
    VigenteDesde        DATE          NOT NULL,
    VigenteHasta        DATE          NOT NULL CONSTRAINT DF_SCD4_Hasta DEFAULT ('9999-12-31'),
    EsVigente           BIT           NOT NULL CONSTRAINT DF_SCD4_Vigente DEFAULT (1),
    TipoMovimiento      VARCHAR(10)   NOT NULL,   -- ALTA / CAMBIO
    AtributosCambiados  NVARCHAR(200) NULL,       -- ej: 'ciudad, segmento'
    LoteCargaId         INT           NOT NULL,
    FechaCargaDW        DATETIME2(0)  NOT NULL CONSTRAINT DF_SCD4_Carga DEFAULT SYSDATETIME()
);
GO
CREATE UNIQUE INDEX UX_HistClienteSCD4_Vigente ON gold.HistClienteSCD4 (IdCliente) WHERE EsVigente = 1;
GO

/* ---------------------------------------------------------------------
   gold.DimClienteSCD6 -> hibrida 1 + 2 + 3
     Segmento        : tipo 2 (nueva fila por cada cambio)
     CiudadHistorica : ciudad vigente cuando nacio esa version
     CiudadActual    : tipo 1 (se sobrescribe en TODAS las filas del cliente)
     CiudadAnterior  : tipo 3 (valor previo, en todas las filas)
   --------------------------------------------------------------------- */
CREATE TABLE gold.DimClienteSCD6 (
    ClienteSK        INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_DimClienteSCD6 PRIMARY KEY,
    IdCliente        INT           NOT NULL,
    Nombre           NVARCHAR(150) NOT NULL,
    Segmento         NVARCHAR(30)  NOT NULL,
    CiudadHistorica  NVARCHAR(100) NOT NULL,
    CiudadActual     NVARCHAR(100) NOT NULL,
    CiudadAnterior   NVARCHAR(100) NULL,
    FechaInicio      DATE          NOT NULL,
    FechaFin         DATE          NOT NULL CONSTRAINT DF_SCD6_FechaFin DEFAULT ('9999-12-31'),
    EsActual         BIT           NOT NULL CONSTRAINT DF_SCD6_EsActual DEFAULT (1),
    NumeroVersion    INT           NOT NULL,
    LoteCargaId      INT           NOT NULL,
    FechaCargaDW     DATETIME2(0)  NOT NULL CONSTRAINT DF_SCD6_Carga DEFAULT SYSDATETIME()
);
GO
CREATE UNIQUE INDEX UX_DimClienteSCD6_Actual ON gold.DimClienteSCD6 (IdCliente) WHERE EsActual = 1;
GO

/* ---------------------------------------------------------------------
   Control SCD0: cambios recibidos en atributos que NO se deben modificar
   --------------------------------------------------------------------- */
CREATE TABLE etl.AlertaCambioSCD0 (
    AlertaId        INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_AlertaCambioSCD0 PRIMARY KEY,
    LoteCargaId     INT           NOT NULL,
    IdCliente       INT           NOT NULL,
    Atributo        VARCHAR(50)   NOT NULL,
    ValorGuardado   NVARCHAR(100) NULL,
    ValorRecibido   NVARCHAR(100) NULL,
    Accion          NVARCHAR(100) NOT NULL CONSTRAINT DF_AlertaSCD0_Accion DEFAULT N'Ignorado (SCD0): se conserva el valor original',
    FechaDeteccion  DATETIME2(0)  NOT NULL CONSTRAINT DF_AlertaSCD0_Fecha DEFAULT SYSDATETIME(),
    CONSTRAINT UQ_AlertaSCD0 UNIQUE (LoteCargaId, IdCliente, Atributo)
);
GO

/* Un lote queda "superado" si ya se completo un lote posterior.
   Sirve para no devolver Gold a un estado viejo al reprocesar. */
CREATE OR ALTER FUNCTION etl.fn_LoteSuperado (@LoteCargaId INT)
RETURNS BIT
AS
BEGIN
    RETURN CASE WHEN EXISTS (SELECT 1 FROM etl.LoteCarga
                             WHERE LoteCargaId > @LoteCargaId AND Estado = 'COMPLETADO')
                THEN 1 ELSE 0 END;
END;
GO

PRINT 'Modelo Gold creado.';
GO
