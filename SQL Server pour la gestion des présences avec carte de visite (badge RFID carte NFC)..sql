/******************************************************************************************
    BASE DE DONNÉES : GESTION PRESENCE PAR CARTE DE VISITE (BADGE)
    SGBD : MICROSOFT SQL SERVER
******************************************************************************************/

/******************************************************************************************
    1 CREATION BASE
******************************************************************************************/
CREATE DATABASE GestionPresenceCarte;
GO

USE GestionPresenceCarte;
GO

/***************************************************************************************
    2 TABLES PRINCIPALES
***************************************************************************************/

-------------------------------------------------------
-- TABLE DEPARTEMENTS
-------------------------------------------------------
CREATE TABLE Departements (
    IdDepartement INT IDENTITY(1,1) PRIMARY KEY,
    NomDepartement NVARCHAR(100) NOT NULL UNIQUE,
    Description NVARCHAR(255),
    DateCreation DATETIME DEFAULT GETDATE()
);

-------------------------------------------------------
-- TABLE EMPLOYES
-------------------------------------------------------
CREATE TABLE Employes (
    IdEmploye INT IDENTITY(1,1) PRIMARY KEY,
    Matricule NVARCHAR(50) NOT NULL UNIQUE,
    Nom NVARCHAR(100) NOT NULL,
    PostNom NVARCHAR(100),
    Prenom NVARCHAR(100),
    Sexe CHAR(1) CHECK (Sexe IN ('M','F')),
    Telephone NVARCHAR(20),
    Email NVARCHAR(150),
    Adresse NVARCHAR(255),
    DateNaissance DATE,
    DateEmbauche DATE NOT NULL,
    Statut NVARCHAR(50) DEFAULT 'ACTIF',
    IdDepartement INT,
    DateCreation DATETIME DEFAULT GETDATE(),
    CONSTRAINT FK_Employe_Departement FOREIGN KEY (IdDepartement)
        REFERENCES Departements(IdDepartement)
);

-------------------------------------------------------
-- TABLE CARTES (BADGES)
-------------------------------------------------------
CREATE TABLE Cartes (
    IdCarte INT IDENTITY(1,1) PRIMARY KEY,
    NumeroCarte NVARCHAR(100) NOT NULL UNIQUE,
    UID_RFID NVARCHAR(100) NOT NULL UNIQUE,
    IdEmploye INT NOT NULL,
    DateAttribution DATETIME DEFAULT GETDATE(),
    DateExpiration DATE,
    Statut NVARCHAR(50) DEFAULT 'ACTIVE',
    CONSTRAINT FK_Carte_Employe FOREIGN KEY (IdEmploye)
        REFERENCES Employes(IdEmploye)
        ON DELETE CASCADE
);

-------------------------------------------------------
-- TABLE TERMINAUX (LECTEURS DE BADGE)
-------------------------------------------------------
CREATE TABLE Terminaux (
    IdTerminal INT IDENTITY(1,1) PRIMARY KEY,
    NomTerminal NVARCHAR(100) NOT NULL,
    Localisation NVARCHAR(150),
    AdresseIP NVARCHAR(50),
    Actif BIT DEFAULT 1,
    DateInstallation DATETIME DEFAULT GETDATE()
);

-------------------------------------------------------
-- TABLE PRESENCES
-------------------------------------------------------
CREATE TABLE Presences (
    IdPresence INT IDENTITY(1,1) PRIMARY KEY,
    IdEmploye INT NOT NULL,
    IdCarte INT NOT NULL,
    IdTerminal INT NOT NULL,
    DateHeurePassage DATETIME NOT NULL DEFAULT GETDATE(),
    TypePassage NVARCHAR(20) CHECK (TypePassage IN ('ENTREE','SORTIE')),
    CONSTRAINT FK_Presence_Employe FOREIGN KEY (IdEmploye)
        REFERENCES Employes(IdEmploye),
    CONSTRAINT FK_Presence_Carte FOREIGN KEY (IdCarte)
        REFERENCES Cartes(IdCarte),
    CONSTRAINT FK_Presence_Terminal FOREIGN KEY (IdTerminal)
        REFERENCES Terminaux(IdTerminal)
);

-------------------------------------------------------
-- TABLE JOURNAL AUDIT
-------------------------------------------------------
CREATE TABLE AuditPresence (
    IdAudit INT IDENTITY(1,1) PRIMARY KEY,
    IdPresence INT,
    ActionEffectuee NVARCHAR(100),
    DateAction DATETIME DEFAULT GETDATE(),
    Utilisateur NVARCHAR(150) DEFAULT SYSTEM_USER
);

------------------------------------------------------------------------------------------
-- INDEX POUR PERFORMANCE
------------------------------------------------------------------------------------------
CREATE INDEX IDX_Presence_Date ON Presences(DateHeurePassage);
CREATE INDEX IDX_Employe_Matricule ON Employes(Matricule);
CREATE INDEX IDX_Carte_UID ON Cartes(UID_RFID);

------------------------------------------------------------------------------------------
-- TRIGGER : AUDIT AUTOMATIQUE DES PASSAGES
------------------------------------------------------------------------------------------
GO
CREATE TRIGGER TR_AuditPresence
ON Presences
AFTER INSERT
AS
BEGIN
    INSERT INTO AuditPresence(IdPresence, ActionEffectuee)
    SELECT IdPresence, 'PASSAGE ENREGISTRE'
    FROM inserted;
END;
GO

------------------------------------------------------------------------------------------
-- TRIGGER : VERIFIER SI CARTE ACTIVE
------------------------------------------------------------------------------------------
GO
CREATE TRIGGER TR_VerifierCarteActive
ON Presences
INSTEAD OF INSERT
AS
BEGIN
    IF EXISTS (
        SELECT 1
        FROM inserted i
        JOIN Cartes c ON i.IdCarte = c.IdCarte
        WHERE c.Statut <> 'ACTIVE'
           OR (c.DateExpiration IS NOT NULL AND c.DateExpiration < GETDATE())
    )
    BEGIN
        RAISERROR ('CARTE INACTIVE OU EXPIREE', 16, 1);
        ROLLBACK TRANSACTION;
        RETURN;
    END

    INSERT INTO Presences(IdEmploye, IdCarte, IdTerminal, DateHeurePassage, TypePassage)
    SELECT IdEmploye, IdCarte, IdTerminal, DateHeurePassage, TypePassage
    FROM inserted;
END;
GO

------------------------------------------------------------------------------------------
-- PROCEDURE : ENREGISTRER PASSAGE BADGE
------------------------------------------------------------------------------------------
GO
CREATE PROCEDURE EnregistrerPassage
    @UID_RFID NVARCHAR(100),
    @IdTerminal INT,
    @TypePassage NVARCHAR(20)
AS
BEGIN
    DECLARE @IdCarte INT, @IdEmploye INT;

    SELECT @IdCarte = IdCarte, @IdEmploye = IdEmploye
    FROM Cartes
    WHERE UID_RFID = @UID_RFID;

    IF @IdCarte IS NULL
    BEGIN
        RAISERROR('CARTE INCONNUE',16,1);
        RETURN;
    END

    INSERT INTO Presences(IdEmploye, IdCarte, IdTerminal, TypePassage)
    VALUES(@IdEmploye, @IdCarte, @IdTerminal, @TypePassage);
END;
GO

------------------------------------------------------------------------------------------
-- VUE : RAPPORT PRESENCE JOURNALIER
------------------------------------------------------------------------------------------
CREATE VIEW Vue_Presence_Journaliere
AS
SELECT 
    e.Matricule,
    e.Nom,
    e.Prenom,
    d.NomDepartement,
    p.TypePassage,
    p.DateHeurePassage
FROM Presences p
JOIN Employes e ON p.IdEmploye = e.IdEmploye
LEFT JOIN Departements d ON e.IdDepartement = d.IdDepartement;
GO

------------------------------------------------------------------------------------------
-- ROLES DE SECURITE
------------------------------------------------------------------------------------------
CREATE ROLE AdminPresence;
CREATE ROLE AgentRH;
CREATE ROLE AgentPointage;

GRANT SELECT, INSERT, UPDATE, DELETE ON Employes TO AdminPresence;
GRANT SELECT ON Vue_Presence_Journaliere TO AgentRH;
GRANT EXECUTE ON EnregistrerPassage TO AgentPointage;

------------------------------------------------------------------------------------------
-- DONNEES DE TEST
------------------------------------------------------------------------------------------
INSERT INTO Departements(NomDepartement) VALUES ('INFORMATIQUE'),('RH');

INSERT INTO Employes(Matricule,Nom,Prenom,DateEmbauche,IdDepartement)
VALUES('EMP001','KISUMBA','ABDIEL','2025-01-01',1);

INSERT INTO Cartes(NumeroCarte,UID_RFID,IdEmploye,DateExpiration)
VALUES('CARD001','RFID123456',1,'2030-01-01');

INSERT INTO Terminaux(NomTerminal,Localisation,AdresseIP)
VALUES('ENTREE PRINCIPALE','PORTE A','192.168.1.10');

------------------------------------------------------------------------------------------
-- TEST PASSAGE
------------------------------------------------------------------------------------------
EXEC EnregistrerPassage 'RFID123456',1,'ENTREE';
EXEC EnregistrerPassage 'RFID123456',1,'SORTIE';

------------------------------------------------------------------------------------------
-- FIN
------------------------------------------------------------------------------------------
