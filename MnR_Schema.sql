/* ============================================================================
   M&R (EOR) — Schema สำหรับระบบคีย์ใบประเมินซ่อม + ส่ง EDI ให้สายเรือ ONE
   ----------------------------------------------------------------------------
   ไฟล์นี้รันซ้ำได้ (idempotent) ทุกคำสั่งเช็คก่อนว่ามีอยู่แล้วหรือยัง
   ตารางเดิมที่ใช้งานอยู่: Report.dbo.EstimateH / Report.dbo.EstimateD
     - คีย์หลักเชิงธุรกิจคือ  (ContainerPrefix + ContainerNo, GateInNo)
     - ตู้สายเรือ MSK แยกไปอยู่ Report.dbo.EstMaerskH/D จึงไม่แตะในไฟล์นี้
   ส่วนที่เพิ่ม: คอลัมน์ที่ EDI ของ ONE ต้องใช้แต่ตารางเดิมยังไม่มี
                + ตาราง config/batch/log ของ EDI
                + ตารางรหัสมาตรฐาน CEDEX (location / component / damage / repair)

   รัน:  sqlcmd -S <server> -d Report -i MnR_Schema.sql
   ============================================================================ */

SET NOCOUNT ON;
USE [Report];
GO

/* ===========================================================================
   1) ขยาย Report.dbo.EstimateH
      ค่าที่ ONE EDI (เรคคอร์ด WESTIM) บังคับหรือใช้คำนวณ แต่ตารางเดิมไม่มี
   =========================================================================== */
IF OBJECT_ID('Report.dbo.EstimateH', 'U') IS NULL
    RAISERROR('ไม่พบตาราง Report.dbo.EstimateH — ตรวจสอบว่าเชื่อมต่อฐานข้อมูลถูกตัว', 16, 1);
GO

/* ---- วันที่ของใบประเมิน ----
   ตาราง EstimateH เดิม "ไม่มี" คอลัมน์นี้ มีแต่ CreateDate (วันที่บันทึกแถว)
   ส่วน EstMaerskH ของสายเรือ MSK มี EstimateDate อยู่แล้ว
   EDI บังคับส่งวันที่ประเมิน (WESTIM field 15 ESTIM_DATE) และเป็นวันที่เชิงธุรกิจ
   ที่แก้ย้อนหลังได้ คนละความหมายกับเวลาที่แถวถูกสร้าง จึงเพิ่มเป็นคอลัมน์ของตัวเอง
   แล้วเติมค่าเริ่มต้นจาก CreateDate ให้ใบเก่า (แตะแค่คอลัมน์ใหม่ ไม่แก้ข้อมูลเดิม) */
IF COL_LENGTH('Report.dbo.EstimateH', 'EstimateDate') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD EstimateDate datetime NULL;
GO
UPDATE Report.dbo.EstimateH
SET EstimateDate = CreateDate
WHERE EstimateDate IS NULL AND CreateDate IS NOT NULL;
GO

/* ---- วันที่ตู้เข้าลาน ----
   EDI ส่งไปในช่อง TERM_DATE / TERM_TIME (WESTIM field 24-25)
   ค่าต้นทางคือ Dcms.dbo.Containers.GateInDate หน้าคีย์ดึงมาให้ตอนค้นตู้
   เก็บสำเนาไว้ที่ใบประเมินด้วย เพราะใบที่ส่งไปแล้วต้องคงค่าเดิมไว้
   แม้ข้อมูล Gate-In จะถูกแก้ภายหลัง */
IF COL_LENGTH('Report.dbo.EstimateH', 'GateInDate') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD GateInDate datetime NULL;
GO

/* Revision: ONE ให้แก้ใบประเมินได้ ต้องส่งเลขรอบแก้ไปด้วย (WESTIM field 14, width 1) */
IF COL_LENGTH('Report.dbo.EstimateH', 'RevisionNo') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD RevisionNo char(1) NULL CONSTRAINT DF_EstH_Rev DEFAULT ('0');
GO
/* ISO size/type เช่น L5G1 — WESTIM field 21 EQUIP_CODE */
IF COL_LENGTH('Report.dbo.EstimateH', 'IsoSizeType') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD IsoSizeType varchar(4) NULL;
GO
/* ประเภทอุปกรณ์ เช่น RG (Dry) / RF (Reefer) — WESTIM field 20 EQUIP_TYPE */
IF COL_LENGTH('Report.dbo.EstimateH', 'EquipType') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD EquipType varchar(3) NULL;
GO
/* ตารางค่าแรง/ค่าของที่ใช้อ้างอิง เช่น ONE (ONE_MNR Tariff - Dry Box THA FY2025) */
IF COL_LENGTH('Report.dbo.EstimateH', 'TariffCode') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD TariffCode varchar(10) NULL;
GO
/* หมวดตู้บนหน้า SeaOnline เช่น RG-Box */
IF COL_LENGTH('Report.dbo.EstimateH', 'CategoryCode') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD CategoryCode varchar(10) NULL;
GO
/* ปีเดือนที่ผลิตตู้ รูปแบบ MM/YY — WESTIM field 29 MANU_DATE (บังคับ) */
IF COL_LENGTH('Report.dbo.EstimateH', 'BuiltMMYY') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD BuiltMMYY varchar(5) NULL;
GO
/* ACEP หรือ MM/YY ของการตรวจ CSC — WESTIM field 30 CSC_REEXAM (บังคับ) */
IF COL_LENGTH('Report.dbo.EstimateH', 'CscReexam') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD CscReexam varchar(5) NULL;
GO
/* น้ำหนักบรรทุกสูงสุด (MGW) ที่โชว์บนใบประเมิน */
IF COL_LENGTH('Report.dbo.EstimateH', 'MaxGrossWeight') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD MaxGrossWeight decimal(12,2) NULL;
GO
/* สกุลเงินฐาน — WESTIM field 50 BAS_CURR (บังคับ) ปกติ THB */
IF COL_LENGTH('Report.dbo.EstimateH', 'BaseCurrency') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD BaseCurrency varchar(3) NULL CONSTRAINT DF_EstH_Curr DEFAULT ('THB');
GO
/* ภาษีค่าแรง / ค่าอุปกรณ์ เป็นเปอร์เซ็นต์ (ไทย = 7) */
IF COL_LENGTH('Report.dbo.EstimateH', 'LabourTaxPct') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD LabourTaxPct decimal(5,2) NULL CONSTRAINT DF_EstH_LTax DEFAULT (7);
GO
IF COL_LENGTH('Report.dbo.EstimateH', 'MaterialTaxPct') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD MaterialTaxPct decimal(5,2) NULL CONSTRAINT DF_EstH_MTax DEFAULT (0);
GO
/* เรือ/เที่ยวเรือที่ตู้เข้ามา */
IF COL_LENGTH('Report.dbo.EstimateH', 'VesselName') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD VesselName varchar(35) NULL;
GO
IF COL_LENGTH('Report.dbo.EstimateH', 'VoyageNo') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD VoyageNo varchar(10) NULL;
GO
/* หมายเหตุใบประเมินที่ส่งไปกับ EDI (คนละช่องกับ Remark เดิมที่ใช้สื่อสารภายใน) */
IF COL_LENGTH('Report.dbo.EstimateH', 'EstimateNote') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD EstimateNote nvarchar(500) NULL;
GO
/* หมายเหตุภายใน — พิมพ์ไทยได้ ไม่ส่งออก EDI
   เดิมเข้าใจว่าตาราง EstimateH ของระบบเก่ามีคอลัมน์นี้อยู่แล้ว (คอมเมนต์ด้านบน
   ก็เขียนไว้แบบนั้น) แต่ตรวจกับฐานข้อมูลจริงแล้วไม่มี ทำให้บันทึกใบไม่ผ่าน
   ด้วย "Invalid column name 'Remark'" — ต้องสร้างเองที่นี่ */
IF COL_LENGTH('Report.dbo.EstimateH', 'Remark') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD Remark nvarchar(500) NULL;
GO
/* กรณีเป็นใบแก้ไข ต้องส่งเลข+วันที่ของใบเดิม — WESTIM field 95 O_ESTIM_DATE (บังคับ) */
IF COL_LENGTH('Report.dbo.EstimateH', 'OriginalEstimateNo') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD OriginalEstimateNo varchar(15) NULL;
GO
IF COL_LENGTH('Report.dbo.EstimateH', 'OriginalEstimateDate') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD OriginalEstimateDate datetime NULL;
GO
IF COL_LENGTH('Report.dbo.EstimateH', 'OriginalAmount') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD OriginalAmount decimal(14,2) NULL;
GO

/* ---- ยอดรวมแยกตามสาเหตุความเสียหาย (ตรงกับบล็อก Total บนหน้า SeaOnline) ---- */
IF COL_LENGTH('Report.dbo.EstimateH', 'AmtDamage') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD AmtDamage decimal(14,2) NULL;
GO
IF COL_LENGTH('Report.dbo.EstimateH', 'AmtWearTear') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD AmtWearTear decimal(14,2) NULL;
GO
IF COL_LENGTH('Report.dbo.EstimateH', 'AmtImproper') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD AmtImproper decimal(14,2) NULL;
GO
IF COL_LENGTH('Report.dbo.EstimateH', 'AmtCleaning') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD AmtCleaning decimal(14,2) NULL;
GO
IF COL_LENGTH('Report.dbo.EstimateH', 'AmtTax') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD AmtTax decimal(14,2) NULL;
GO
IF COL_LENGTH('Report.dbo.EstimateH', 'AmtTotal') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD AmtTotal decimal(14,2) NULL;
GO

/* ---- สถานะการส่ง EDI ---- */
/* EdiStatus: NEW = ยังไม่ส่ง, QUEUED = รอรอบส่ง, SENT = ส่งแล้ว, ACK = สายเรือตอบรับ,
              REJECT = สายเรือปฏิเสธ, HOLD = พักไว้ไม่ส่ง */
IF COL_LENGTH('Report.dbo.EstimateH', 'EdiStatus') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD EdiStatus varchar(10) NULL CONSTRAINT DF_EstH_EdiSt DEFAULT ('NEW');
GO
IF COL_LENGTH('Report.dbo.EstimateH', 'EdiBatchNo') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD EdiBatchNo varchar(30) NULL;
GO
IF COL_LENGTH('Report.dbo.EstimateH', 'EdiSentDate') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD EdiSentDate datetime NULL;
GO
IF COL_LENGTH('Report.dbo.EstimateH', 'EdiAckDate') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD EdiAckDate datetime NULL;
GO
IF COL_LENGTH('Report.dbo.EstimateH', 'EdiMessage') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD EdiMessage nvarchar(500) NULL;
GO
/* ---- คำสั่งที่ ONE auditor ส่งกลับมา (ONE_EDI_GUIDE_v101 ข้อ 4.2) ----
   ผู้ขายได้รายงานสรุปทางอีเมลวันละ 2 ครั้ง พร้อมคำสั่งล่าสุดของแต่ละใบ
   ค่าที่เป็นไปได้ดูที่ Report.dbo.MnR_Code WHERE CodeKind = 'INS'
     APPROVED / VERIFIED / REVISE / TOTALLOSS / OFFHIRE / CANCEL
   แยกจาก EdiStatus ตั้งใจ — EdiStatus คือ "เราส่งไปถึงไหนแล้ว"
   ส่วน OneInstruction คือ "ONE สั่งอะไรกลับมา" สองอย่างนี้เปลี่ยนคนละจังหวะ */
IF COL_LENGTH('Report.dbo.EstimateH', 'OneInstruction') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD OneInstruction varchar(12) NULL;
GO
IF COL_LENGTH('Report.dbo.EstimateH', 'OneInstructionDate') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD OneInstructionDate datetime NULL;
GO
/* ยอดที่ ONE อนุมัติจริง ซึ่งอาจไม่เท่ากับยอดที่เราเสนอ */
IF COL_LENGTH('Report.dbo.EstimateH', 'OneApprovedAmount') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD OneApprovedAmount decimal(14,2) NULL;
GO

/* ---- ร่องรอยการคีย์ (ใครคีย์จากเครื่องอะไร ใช้ตามรอยเวลามีปัญหาหน้างาน) ---- */
IF COL_LENGTH('Report.dbo.EstimateH', 'UpdateUser') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD UpdateUser varchar(100) NULL;
GO
IF COL_LENGTH('Report.dbo.EstimateH', 'UpdateDate') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD UpdateDate datetime NULL;
GO
/* WEB = คีย์จากหน้าเว็บนี้, MOBILE = มือถือ/แท็บเล็ต, API = ยิงเข้ามาทาง API, LEGACY = ระบบเดิม */
IF COL_LENGTH('Report.dbo.EstimateH', 'SourceApp') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD SourceApp varchar(10) NULL;
GO

/* ===========================================================================
   2) ขยาย Report.dbo.EstimateD
      ตารางเดิมมี SeqNo/CompCode/RepairCode/LocationCode/DamageCode/Lenght/Width/
      Qty/Manhours/HoursCost/Material/Party/Material1-3 อยู่แล้ว
   =========================================================================== */
/* WESTIMDT field 22 HEIGHT (8,2) */
IF COL_LENGTH('Report.dbo.EstimateD', 'Height') IS NULL
    ALTER TABLE Report.dbo.EstimateD ADD Height decimal(10,2) NULL;
GO
/* WESTIMDT field 23 UNITS — บังคับเมื่อ LENGTH>0 หรือ WIDTH>0 ค่าที่ใช้ได้: CMT MMT MTR FOT INH */
IF COL_LENGTH('Report.dbo.EstimateD', 'UnitOfMeasure') IS NULL
    ALTER TABLE Report.dbo.EstimateD ADD UnitOfMeasure varchar(3) NULL CONSTRAINT DF_EstD_UOM DEFAULT ('MMT');
GO
/* ช่อง Repeat บนหน้า SeaOnline = จำนวนครั้งที่ความเสียหายแบบเดียวกันซ้ำในตำแหน่งเดียวกัน */
IF COL_LENGTH('Report.dbo.EstimateD', 'RepeatQty') IS NULL
    ALTER TABLE Report.dbo.EstimateD ADD RepeatQty int NULL CONSTRAINT DF_EstD_Rep DEFAULT (1);
GO
/* ช่อง Type บนหน้า SeaOnline: DM = Damage, WT = Wear&Tear, IM = Improper use, CL = Cleaning
   ตัวนี้เป็นตัวตัดสินว่ายอดบรรทัดจะไปรวมที่ AmtDamage/AmtWearTear/AmtImproper/AmtCleaning */
IF COL_LENGTH('Report.dbo.EstimateD', 'DamageType') IS NULL
    ALTER TABLE Report.dbo.EstimateD ADD DamageType varchar(2) NULL;
GO
/* รหัส Part (CEDEX part code) — คนละตัวกับ CompCode */
IF COL_LENGTH('Report.dbo.EstimateD', 'PartCode') IS NULL
    ALTER TABLE Report.dbo.EstimateD ADD PartCode varchar(10) NULL;
GO
/* รูปถ่ายความเสียหายของบรรทัดนี้ เก็บเป็น path ใต้ \\krc-nt1\EIR\ (คนละ path กับรูป EIR) */
IF COL_LENGTH('Report.dbo.EstimateD', 'PhotoPath') IS NULL
    ALTER TABLE Report.dbo.EstimateD ADD PhotoPath nvarchar(300) NULL;
GO
IF COL_LENGTH('Report.dbo.EstimateD', 'LineNote') IS NULL
    ALTER TABLE Report.dbo.EstimateD ADD LineNote nvarchar(300) NULL;
GO
/* ยอดรวมของบรรทัด = ค่าแรง + ค่าอุปกรณ์ เก็บไว้เพื่อไม่ต้องคำนวณซ้ำตอนทำรายงาน */
IF COL_LENGTH('Report.dbo.EstimateD', 'LineAmount') IS NULL
    ALTER TABLE Report.dbo.EstimateD ADD LineAmount decimal(14,2) NULL;
GO
IF COL_LENGTH('Report.dbo.EstimateD', 'UpdateUser') IS NULL
    ALTER TABLE Report.dbo.EstimateD ADD UpdateUser varchar(100) NULL;
GO
IF COL_LENGTH('Report.dbo.EstimateD', 'UpdateDate') IS NULL
    ALTER TABLE Report.dbo.EstimateD ADD UpdateDate datetime NULL;
GO

/* ===========================================================================
   3) MnR_EdiConfig — ตั้งค่าการส่ง EDI แยกตามสายเรือ
      หน้า MnR_Config.aspx เขียนตารางนี้ ตัว generator อ่านตารางนี้
   =========================================================================== */
IF OBJECT_ID('Report.dbo.MnR_EdiConfig', 'U') IS NULL
BEGIN
    CREATE TABLE Report.dbo.MnR_EdiConfig
    (
        ConfigId        int IDENTITY(1,1) NOT NULL CONSTRAINT PK_MnREdiConfig PRIMARY KEY,
        OperatorCode    varchar(10)    NOT NULL,   /* สายเรือ เช่น ONE */
        ConfigName      nvarchar(100)  NOT NULL,
        IsActive        bit            NOT NULL CONSTRAINT DF_MnRCfg_Act DEFAULT (1),

        /* ---- ค่าที่ต้องเติมลงหัวเรคคอร์ด EDI ---- */
        DepotCode       varchar(9)     NULL,       /* WESTIM field 40 DPT_TRM   เช่น THLCHKRCA */
        LessorCode      varchar(9)     NULL,       /* WESTIM field 34 LSR_OWNER เช่น ONE */
        ShopCode        varchar(10)    NULL,
        BaseCurrency    varchar(3)     NULL CONSTRAINT DF_MnRCfg_Curr DEFAULT ('THB'),
        LabourRate      decimal(10,2)  NULL,       /* ค่าแรงต่อชั่วโมง */
        LabourTaxPct    decimal(5,2)   NULL CONSTRAINT DF_MnRCfg_LTax DEFAULT (7),
        MaterialTaxPct  decimal(5,2)   NULL CONSTRAINT DF_MnRCfg_MTax DEFAULT (7),
        DefaultUom      varchar(3)     NULL CONSTRAINT DF_MnRCfg_UOM  DEFAULT ('MMT'),
        TariffCode      varchar(10)    NULL,

        /* ---- ปลายทาง ---- */
        /* Transport: EMAIL = แนบไฟล์ส่งอีเมล (วิธีที่ ONE ใช้จริง — ดู README ข้อ 6),
                      FILE  = วางไฟล์ไว้ที่ FolderPath แล้วให้คนหรือระบบอื่นเอาไปส่ง,
                      SFTP  = ส่งขึ้น host, BOTH = FILE + SFTP
           ONE_EDI_GUIDE_v101 ข้อ 4.1 ระบุว่าให้แนบไฟล์ส่งจาก Data Upload Email Address
           ที่ลงทะเบียนไว้ ไม่มีช่องทาง SFTP ให้ จึงใช้ EMAIL หรือ FILE เป็นหลัก */
        Transport       varchar(10)    NOT NULL CONSTRAINT DF_MnRCfg_Tr DEFAULT ('FILE'),
        FolderPath      nvarchar(300)  NULL,       /* เช่น \\krc-nt1\EIR\EDI\ONE\Out\ */
        ArchivePath     nvarchar(300)  NULL,
        SftpHost        varchar(120)   NULL,
        SftpPort        int            NULL CONSTRAINT DF_MnRCfg_Port DEFAULT (22),
        SftpUser        varchar(120)   NULL,
        SftpPassword    varchar(200)   NULL,       /* เก็บเป็น DPAPI blob ไม่ใช่ plain text */
        SftpRemoteDir   nvarchar(300)  NULL,

        /* ---- อีเมลที่ลงทะเบียนไว้กับ SeaOnline (ONE_EDI_GUIDE_v101 ข้อ 3) ----
           UploadEmail  = Data Upload Email Address  ใช้ "ส่งออก" ไฟล์ EDI และรูป
           ReportEmail  = Report Recipients Email Address  ใช้ "รับ" รายงาน/error
           AdminEmail   = Administrative Contact Email Address
           ไฟล์ที่ส่งจากอีเมลอื่นที่ไม่ได้ลงทะเบียน ONE จะไม่รับ */
        UploadEmail     nvarchar(200)  NULL,
        ReportEmail     nvarchar(200)  NULL,
        AdminEmail      nvarchar(200)  NULL,
        VendorCode      varchar(4)     NULL,   /* 4 ตัวอักษรท้ายของ depot code เช่น KRCA */

        /* ---- รูปแบบชื่อไฟล์ ---- */
        /* token ที่แทนได้: {REC} {DEPOT} {yyyy} {MM} {dd} {HH} {mm} {ss} {SEQ} */
        FilePattern     nvarchar(200)  NULL,
        LineEnding      varchar(4)     NULL CONSTRAINT DF_MnRCfg_LE DEFAULT ('CRLF'),
        FileEncoding    varchar(20)    NULL CONSTRAINT DF_MnRCfg_Enc DEFAULT ('ASCII'),
        PadTrailing     bit            NOT NULL CONSTRAINT DF_MnRCfg_Pad DEFAULT (1),  /* เติมช่องว่างท้ายบรรทัดให้ครบความยาวเรคคอร์ด */

        /* ---- รอบการส่ง ---- */
        AutoSend        bit            NOT NULL CONSTRAINT DF_MnRCfg_Auto DEFAULT (0),
        SendOnApprove   bit            NOT NULL CONSTRAINT DF_MnRCfg_OnAp DEFAULT (1),
        Remark          nvarchar(500)  NULL,

        CreateUser      varchar(100)   NULL,
        CreateDate      datetime       NULL CONSTRAINT DF_MnRCfg_CD DEFAULT (GETDATE()),
        UpdateUser      varchar(100)   NULL,
        UpdateDate      datetime       NULL
    );

    CREATE UNIQUE INDEX UX_MnREdiConfig_Op ON Report.dbo.MnR_EdiConfig (OperatorCode);
END
GO

/* ---- คอลัมน์ที่เพิ่มทีหลัง ----
   สี่ตัวนี้อยู่ใน CREATE TABLE ด้านบนด้วย ซึ่งใช้ได้กับการติดตั้งใหม่เท่านั้น
   เครื่องที่เคยรันไฟล์รุ่นก่อนไปแล้ว ตารางมีอยู่แล้ว บล็อก CREATE จึงถูกข้าม
   ต้องมี ALTER แยกไว้ด้วย ไม่งั้นคอลัมน์ใหม่จะไม่เกิดและหน้า Config จะพัง */
IF COL_LENGTH('Report.dbo.MnR_EdiConfig', 'UploadEmail') IS NULL
    ALTER TABLE Report.dbo.MnR_EdiConfig ADD UploadEmail nvarchar(200) NULL;
GO
IF COL_LENGTH('Report.dbo.MnR_EdiConfig', 'ReportEmail') IS NULL
    ALTER TABLE Report.dbo.MnR_EdiConfig ADD ReportEmail nvarchar(200) NULL;
GO
IF COL_LENGTH('Report.dbo.MnR_EdiConfig', 'AdminEmail') IS NULL
    ALTER TABLE Report.dbo.MnR_EdiConfig ADD AdminEmail nvarchar(200) NULL;
GO
IF COL_LENGTH('Report.dbo.MnR_EdiConfig', 'VendorCode') IS NULL
    ALTER TABLE Report.dbo.MnR_EdiConfig ADD VendorCode varchar(4) NULL;
GO

/* ค่าเริ่มต้นของ ONE
   DepotCode = THLCHKRCA  <-- รหัสที่ ONE (Ivan) ออกให้ใหม่สำหรับบัญชี EDI ทางอีเมล
   ย้ำจากอีเมล: บัญชี EDI เป็นบัญชีแยกจาก install based application เดิม ไม่มี login id
                ทุกรายการรับส่งผ่านอีเมลที่ลงทะเบียนไว้
   ระวัง: อย่าเอารหัสของบัญชีโปรแกรมเดิม (THLCHKRC5 ฯลฯ) มาใช้กับ EDI */
IF NOT EXISTS (SELECT 1 FROM Report.dbo.MnR_EdiConfig WHERE OperatorCode = 'ONE')
    INSERT INTO Report.dbo.MnR_EdiConfig
        (OperatorCode, ConfigName, DepotCode, LessorCode, BaseCurrency, LabourRate, LabourTaxPct, MaterialTaxPct,
         DefaultUom, TariffCode, Transport, FolderPath, ArchivePath, FilePattern, CreateUser)
    VALUES
        ('ONE', N'ONE — Repair Estimate EDI (APP1 v1.07)', 'THLCHKRCA', 'ONE', 'THB', 80, 7, 0,
         'MMT', 'ONE', 'FILE', '\\krc-nt1\EIR\EDI\ONE\Out\', '\\krc-nt1\EIR\EDI\ONE\Archive\',
         '{REC}_{DEPOT}_{yyyy}{MM}{dd}{HH}{mm}{ss}.txt', 'system');
GO

/* ถ้าเคยรันไฟล์รุ่นก่อนไปแล้ว แถวของ ONE จะมี DepotCode เป็น THLCHKRC5
   ซึ่งเป็นรหัสของบัญชีโปรแกรมเดิม ไม่ใช่บัญชี EDI — แก้ให้เฉพาะกรณีที่ยังเป็นค่านั้น
   ถ้าผู้ใช้ตั้งเป็นค่าอื่นเองไว้แล้ว จะไม่แตะ */
IF EXISTS (SELECT 1 FROM Report.dbo.MnR_EdiConfig
           WHERE OperatorCode = 'ONE' AND LTRIM(RTRIM(DepotCode)) = 'THLCHKRC5')
BEGIN
    UPDATE Report.dbo.MnR_EdiConfig
    SET DepotCode = 'THLCHKRCA', UpdateDate = GETDATE(), UpdateUser = 'MnR_Schema.sql'
    WHERE OperatorCode = 'ONE';
    PRINT N'แก้ DepotCode ของ ONE จาก THLCHKRC5 เป็น THLCHKRCA แล้ว';
END
GO

/* เครื่องที่รันไฟล์รุ่นก่อนไปแล้ว แถวของ ONE ยังไม่มีค่าแรงต่อชั่วโมง
   เติมให้เฉพาะกรณีที่ยังว่างหรือเป็น 0 — ถ้าตั้งค่าเองไว้แล้วจะไม่แตะ
   ค่า 80 มาจากหน้าจอ Estimate of Repairs ของ ONE ที่ใช้งานจริง */
UPDATE Report.dbo.MnR_EdiConfig
SET LabourRate = 80, MaterialTaxPct = 0, UpdateDate = GETDATE(), UpdateUser = 'MnR_Schema.sql'
WHERE OperatorCode = 'ONE' AND ISNULL(LabourRate, 0) = 0;
GO

/* ===========================================================================
   4) MnR_EdiBatch — 1 แถว = 1 ไฟล์ EDI ที่สร้างขึ้น
   =========================================================================== */
IF OBJECT_ID('Report.dbo.MnR_EdiBatch', 'U') IS NULL
BEGIN
    CREATE TABLE Report.dbo.MnR_EdiBatch
    (
        BatchNo       varchar(30)   NOT NULL CONSTRAINT PK_MnREdiBatch PRIMARY KEY,
        OperatorCode  varchar(10)   NOT NULL,
        RecordType    varchar(10)   NOT NULL,   /* WESTIM | WESTIMDT | GATEIN */
        FileName      nvarchar(200) NULL,
        FilePath      nvarchar(400) NULL,
        LineCount     int           NULL,
        ByteCount     int           NULL,
        /* IsTest = 1 คือไฟล์ที่เจนจากหน้า MnR_EdiTest.aspx ไม่ใช่ของจริง ไม่ไปแตะสถานะใบประเมิน */
        IsTest        bit           NOT NULL CONSTRAINT DF_MnRBat_Test DEFAULT (0),
        /* Status: BUILT = สร้างไฟล์แล้ว, SENT = ส่งแล้ว, FAILED = ส่งไม่สำเร็จ, VOID = ยกเลิก */
        Status        varchar(10)   NOT NULL CONSTRAINT DF_MnRBat_St DEFAULT ('BUILT'),
        Message       nvarchar(1000) NULL,
        Checksum      varchar(64)   NULL,
        BuildDate     datetime      NULL CONSTRAINT DF_MnRBat_BD DEFAULT (GETDATE()),
        BuildUser     varchar(100)  NULL,
        SentDate      datetime      NULL
    );
    CREATE INDEX IX_MnREdiBatch_Date ON Report.dbo.MnR_EdiBatch (BuildDate DESC);
    CREATE INDEX IX_MnREdiBatch_St   ON Report.dbo.MnR_EdiBatch (Status, OperatorCode);
END
GO

/* ===========================================================================
   5) MnR_EdiBatchItem — ใบประเมินที่อยู่ในไฟล์นั้น ใช้ตามรอยว่าใบไหนไปกับไฟล์ไหน
   =========================================================================== */
IF OBJECT_ID('Report.dbo.MnR_EdiBatchItem', 'U') IS NULL
BEGIN
    /* ชื่อคอลัมน์ห้ามใช้ LineNo — LINENO เป็นคำสงวนเก่าของ T-SQL ที่ยังสงวนอยู่
       ใส่เป็นชื่อคอลัมน์ตรง ๆ จะได้ Msg 156 "Incorrect syntax near the keyword 'LineNo'" */
    CREATE TABLE Report.dbo.MnR_EdiBatchItem
    (
        BatchNo     varchar(30) NOT NULL,
        EstimateNo  varchar(15) NOT NULL,
        ItemNo      int         NOT NULL,
        CONSTRAINT PK_MnREdiBatchItem PRIMARY KEY (BatchNo, EstimateNo, ItemNo)
    );
END
GO

/* ===========================================================================
   5ข) MnR_EdiGateIn — ทะเบียนตู้ที่ออกไฟล์ GATEIN ไปแล้ว (หน้า MnR_GateIn.aspx)

   คนละเส้นทางกับ MnR_EdiBatchItem : ตัวนั้นคีย์ด้วยเลขใบประเมิน
   ส่วน GATEIN ชุดนี้ออกจาก "สถานะตู้ในลาน" (ContainerStatusD.AVStatus = 'Y')
   ซึ่งตู้อาจไม่มีใบประเมินเลยก็ได้ จึงต้องคีย์ด้วย Gate-In + เลขตู้

   ★ PRIMARY KEY (GateInNo, ContainerNo) คือตัวกัน "ออกไฟล์ซ้ำ" ตัวจริง
     บังคับที่ฐานข้อมูล ไม่ใช่แค่ชั้นหน้าจอ — สองคนกดพร้อมกันคนละเครื่อง
     คนที่สอง insert ไม่ผ่านเอง ถ้ากันแค่ด้วย SELECT ก่อน INSERT
     จะมีช่องว่างที่ทั้งคู่เห็นว่า "ยังไม่เคยส่ง" แล้วส่งซ้ำทั้งคู่
   =========================================================================== */
IF OBJECT_ID('Report.dbo.MnR_EdiGateIn', 'U') IS NULL
BEGIN
    CREATE TABLE Report.dbo.MnR_EdiGateIn
    (
        GateInNo     varchar(40)   NOT NULL,
        ContainerNo  varchar(20)   NOT NULL,   /* prefix + number ติดกัน */
        OperatorCode varchar(10)   NULL,
        BatchNo      varchar(30)   NULL,
        SentDate     datetime      NOT NULL CONSTRAINT DF_MnRGateIn_SD DEFAULT (GETDATE()),
        SentUser     varchar(100)  NULL,
        Remark       nvarchar(300) NULL,
        CONSTRAINT PK_MnREdiGateIn PRIMARY KEY (GateInNo, ContainerNo)
    );
    CREATE INDEX IX_MnREdiGateIn_Batch ON Report.dbo.MnR_EdiGateIn (BatchNo);
    CREATE INDEX IX_MnREdiGateIn_Date  ON Report.dbo.MnR_EdiGateIn (SentDate DESC);
END
GO

/* ===========================================================================
   6) MnR_EdiLog — log ทุกการกระทำ ใช้เป็นแหล่งข้อมูลหน้า MnR_Monitor.aspx
   =========================================================================== */
IF OBJECT_ID('Report.dbo.MnR_EdiLog', 'U') IS NULL
BEGIN
    CREATE TABLE Report.dbo.MnR_EdiLog
    (
        LogId       bigint IDENTITY(1,1) NOT NULL CONSTRAINT PK_MnREdiLog PRIMARY KEY,
        LogDate     datetime      NOT NULL CONSTRAINT DF_MnRLog_D DEFAULT (GETDATE()),
        /* Level: INFO | WARN | ERROR */
        Level       varchar(5)    NOT NULL CONSTRAINT DF_MnRLog_L DEFAULT ('INFO'),
        /* Action: SAVE | APPROVE | BUILD | SEND | ACK | REJECT | VALIDATE | TESTGEN */
        Action      varchar(20)   NOT NULL,
        OperatorCode varchar(10)  NULL,
        EstimateNo  varchar(15)   NULL,
        BatchNo     varchar(30)   NULL,
        Message     nvarchar(2000) NULL,
        ByUser      varchar(100)  NULL,
        SourceApp   varchar(10)   NULL
    );
    CREATE INDEX IX_MnREdiLog_Date ON Report.dbo.MnR_EdiLog (LogDate DESC);
    CREATE INDEX IX_MnREdiLog_Est  ON Report.dbo.MnR_EdiLog (EstimateNo);
END
GO

/* ===========================================================================
   7) รหัสมาตรฐาน CEDEX — ใช้เป็นตัวเลือกบนหน้าคีย์ และตรวจความถูกต้องก่อนส่ง EDI
      CodeKind: LOC = ตำแหน่ง, CMP = ชิ้นส่วน, DMG = ลักษณะเสียหาย,
                RPR = วิธีซ่อม, TYP = ประเภทสาเหตุ, UOM = หน่วยวัด
   =========================================================================== */
IF OBJECT_ID('Report.dbo.MnR_Code', 'U') IS NULL
BEGIN
    CREATE TABLE Report.dbo.MnR_Code
    (
        CodeKind    varchar(3)     NOT NULL,
        Code        varchar(10)    NOT NULL,
        /* ชิ้นส่วนเดียวกันอยู่ได้หลาย Part (FAN อยู่ทั้ง Condenser และ Evapolator)
           จึงต้องอยู่ในคีย์หลักด้วย — ว่างคือรหัสชนิดที่ไม่มี Part เช่น DMG / RPR / UOM */
        PartName    varchar(40)    NOT NULL CONSTRAINT DF_MnRCode_Part DEFAULT (''),
        CategoryName varchar(20)   NULL,
        NameEn      nvarchar(150)  NULL,
        NameTh      nvarchar(150)  NULL,
        /* จำกัดรหัสให้ใช้ได้เฉพาะบางสายเรือ ว่าง = ใช้ได้ทุกสายเรือ */
        OperatorCode varchar(10)   NULL,
        /* ชั่วโมงค่าแรงมาตรฐาน / ค่าอุปกรณ์มาตรฐาน ใช้เป็นค่าตั้งต้นให้คนคีย์ ลดการพิมพ์ */
        StdHours    decimal(10,2)  NULL,
        StdMaterial decimal(14,2)  NULL,
        SortNo      int            NULL,
        IsActive    bit            NOT NULL CONSTRAINT DF_MnRCode_Act DEFAULT (1),
        CONSTRAINT PK_MnRCode PRIMARY KEY (CodeKind, Code, PartName)
    );
    CREATE INDEX IX_MnRCode_Kind ON Report.dbo.MnR_Code (CodeKind, IsActive, SortNo);
END
GO

/* ---- seed: หน่วยวัดที่ ONE EDI ยอมรับ (WESTIMDT field 23) ---- */
MERGE Report.dbo.MnR_Code AS t
USING (VALUES
    ('UOM','CMT',N'Centimetre',       N'เซนติเมตร', 1),
    ('UOM','MMT',N'Millimetre',       N'มิลลิเมตร', 2),
    ('UOM','MTR',N'Metre',            N'เมตร',      3),
    ('UOM','FOT',N'Foot',             N'ฟุต',       4),
    ('UOM','INH',N'Inch',             N'นิ้ว',       5)
) AS s (CodeKind, Code, NameEn, NameTh, SortNo)
ON t.CodeKind = s.CodeKind AND t.Code = s.Code
WHEN NOT MATCHED THEN INSERT (CodeKind, Code, NameEn, NameTh, SortNo)
     VALUES (s.CodeKind, s.Code, s.NameEn, s.NameTh, s.SortNo);
GO

/* ---- seed: ประเภทสาเหตุ (ช่อง Type บนหน้า SeaOnline) ---- */
MERGE Report.dbo.MnR_Code AS t
USING (VALUES
    ('TYP','DM',N'Damage',        N'ความเสียหาย',        1),
    ('TYP','WT',N'Wear & Tear',   N'เสื่อมสภาพตามการใช้', 2),
    ('TYP','IM',N'Improper Use',  N'ใช้งานผิดวิธี',       3),
    ('TYP','CL',N'Cleaning',      N'ทำความสะอาด',        4)
) AS s (CodeKind, Code, NameEn, NameTh, SortNo)
ON t.CodeKind = s.CodeKind AND t.Code = s.Code
WHEN NOT MATCHED THEN INSERT (CodeKind, Code, NameEn, NameTh, SortNo)
     VALUES (s.CodeKind, s.Code, s.NameEn, s.NameTh, s.SortNo);
GO

/* ---- seed: รหัสตำแหน่ง (LOCATION) ----
   สเปก ONE EDI Appendix II ไม่ได้ให้รหัสตำแหน่งเป็น "รายการ" แต่ให้ "ประกอบขึ้น"
   จาก 4 ตัวอักษร จึงเก็บเป็นชิ้นส่วนไว้ให้หน้าคีย์เอาไปประกอบ ไม่ใช่เก็บเป็นรหัสสำเร็จ

     ตัวที่ 1  ด้านของตู้            CodeKind = 'LF'
     ตัวที่ 2  ส่วนของด้านนั้น        CodeKind = 'LP'
     ตัวที่ 3  ช่วงที่เสียหาย         เลขช่วง (ดูกฎด้านล่าง)
     ตัวที่ 4  ช่วงสุดท้าย            ถ้าเสียหายช่วงเดียวใส่ N
                                     ถ้าหลายช่วงที่ติดกัน ใส่เลขช่วงสุดท้าย
                                     ถ้าหลายช่วงที่ไม่ติดกัน ต้องแยกเป็นหลายบรรทัด

   กฎการแบ่งช่อง (ตัวที่ 3-4)
     หัวตู้และท้ายตู้ (F, D)  แบ่ง 4 ช่อง มองจากด้านประตูเข้าไป ซ้ายไปขวา
         1 = เสามุมซ้าย   2 = ครึ่งซ้าย   3 = ครึ่งขวา   4 = เสามุมขวา
     ด้านข้าง หลังคา พื้น ใต้ท้อง  แบ่งเท่า ๆ กัน
         ตู้ 10 ฟุต / 20 ฟุต  5 ช่อง  เลข 1-5
         ตู้ 30 ฟุต / 40 ฟุต  10 ช่อง เลข 1,2,3,...,9,0

   รหัสรวบยอดที่สเปกกำหนดไว้ตายตัว (ใช้ตรง ๆ ไม่ต้องประกอบ)
     IXXX  งานที่กินหลายด้าน "ภายใน" ตู้     เช่น ล้างไอน้ำ ซ่อมผนังใน
     EXXX  งานที่กินหลายด้าน "ภายนอก" ตู้    เช่น ทำสีนอก ลอกสติ๊กเกอร์
     XXXX  งานที่กินทั้งในและนอก             เช่น ตรวจสภาพ ยกขน ทำใหม่ทั้งตู้
---- */

/* ตัวที่ 1 — ด้านของตู้ */
MERGE Report.dbo.MnR_Code AS t
USING (VALUES
    ('LF','R',N'Right side',          N'ด้านขวา',        1),
    ('LF','L',N'Left side',           N'ด้านซ้าย',       2),
    ('LF','T',N'Roof / top',          N'หลังคา',         3),
    ('LF','B',N'Bottom (floor)',      N'พื้นตู้',         4),
    ('LF','F',N'Front end',           N'หัวตู้',          5),
    ('LF','D',N'Door end (rear)',     N'ด้านประตู',       6),
    ('LF','U',N'Understructure',      N'ใต้ท้องตู้',      7),
    ('LF','X',N'Whole container',     N'ทั้งตู้',         8),
    ('LF','I',N'Container interior',  N'ภายในตู้',        9),
    ('LF','E',N'Container exterior',  N'ภายนอกตู้',      10)
) AS s (CodeKind, Code, NameEn, NameTh, SortNo)
ON t.CodeKind = s.CodeKind AND t.Code = s.Code
WHEN NOT MATCHED THEN INSERT (CodeKind, Code, NameEn, NameTh, SortNo)
     VALUES (s.CodeKind, s.Code, s.NameEn, s.NameTh, s.SortNo);
GO

/* ตัวที่ 2 — ส่วนของด้านนั้น
   ด้านตั้ง (ข้าง หัว ท้าย) แบ่งเป็นครึ่งบน-ล่าง และชิ้นส่วนบน-ล่าง
   ด้านนอน (หลังคา พื้น ใต้ท้อง) แบ่งเป็นครึ่งซ้าย-ขวา เมื่อมองจากด้านประตู */
MERGE Report.dbo.MnR_Code AS t
USING (VALUES
    ('LP','H',N'Upper (higher) component', N'ชิ้นส่วนด้านบน',  1),
    ('LP','T',N'Top half',                 N'ครึ่งบน',         2),
    ('LP','B',N'Bottom half',              N'ครึ่งล่าง',        3),
    ('LP','G',N'Lower component (ground)', N'ชิ้นส่วนติดพื้น',  4),
    ('LP','L',N'Left half',                N'ครึ่งซ้าย',        5),
    ('LP','R',N'Right half',               N'ครึ่งขวา',         6),
    ('LP','X',N'Both halves',              N'ทั้งสองครึ่ง',      7)
) AS s (CodeKind, Code, NameEn, NameTh, SortNo)
ON t.CodeKind = s.CodeKind AND t.Code = s.Code
WHEN NOT MATCHED THEN INSERT (CodeKind, Code, NameEn, NameTh, SortNo)
     VALUES (s.CodeKind, s.Code, s.NameEn, s.NameTh, s.SortNo);
GO

/* รหัสตำแหน่งรวบยอด 3 ตัวที่สเปกกำหนดไว้ตายตัว
   ลบชุดที่ผมเดาไว้ตอนแรกออกก่อน (TOP/BOT/DRR/LSD/RSD/UND/INT/FRT/DB2N)
   รหัสพวกนั้นไม่มีในสเปก ถ้าปล่อยไว้จะโผล่ในตัวเลือกแล้วคนเลือกไปใช้
   ทำให้ ONE ตีกลับทั้งไฟล์ — เก็บเฉพาะที่ผู้ใช้เพิ่มเองโดยระบุสายเรือไว้ */
DELETE FROM Report.dbo.MnR_Code
WHERE CodeKind = 'LOC'
  AND Code NOT IN ('IXXX', 'EXXX', 'XXXX')
  AND (OperatorCode IS NULL OR LTRIM(RTRIM(OperatorCode)) = '');
GO

MERGE Report.dbo.MnR_Code AS t
USING (VALUES
    ('LOC','IXXX',N'Several interior faces',          N'หลายด้านภายในตู้',  1),
    ('LOC','EXXX',N'Several exterior faces',          N'หลายด้านภายนอกตู้', 2),
    ('LOC','XXXX',N'Several interior and exterior',   N'ทั้งในและนอกตู้',   3)
) AS s (CodeKind, Code, NameEn, NameTh, SortNo)
ON t.CodeKind = s.CodeKind AND t.Code = s.Code
WHEN NOT MATCHED THEN INSERT (CodeKind, Code, NameEn, NameTh, SortNo)
     VALUES (s.CodeKind, s.Code, s.NameEn, s.NameTh, s.SortNo);
GO

/* ---- seed: คำสั่งที่ ONE auditor ส่งกลับมา (ONE_EDI_GUIDE_v101 ข้อ 4.2) ----
   ผู้ขายจะได้รายงานสรุปทางอีเมลวันละ 2 ครั้ง พร้อมคำสั่งล่าสุดของแต่ละใบ
   เก็บลง EstimateH.OneInstruction เพื่อให้หน้า Monitor แสดงได้ว่าใบไหนต้องทำอะไรต่อ */
MERGE Report.dbo.MnR_Code AS t
USING (VALUES
    ('INS','APPROVED',  N'Approved to proceed repair with estimated amount', N'อนุมัติให้ซ่อมตามยอดที่เสนอ',      1),
    ('INS','VERIFIED',  N'Verified and waiting for approval from higher level', N'ตรวจแล้ว รออนุมัติจากระดับบน', 2),
    ('INS','REVISE',    N'Requested to revise with higher revision number', N'ให้แก้ไขและขึ้นเลข Revision ใหม่',  3),
    ('INS','TOTALLOSS', N'Total Loss declared, wait for further notice',    N'ประกาศเสียหายทั้งคัน รอแจ้งต่อ',    4),
    ('INS','OFFHIRE',   N'Off Hire declared, wait for further notice',      N'ประกาศคืนตู้ รอแจ้งต่อ',           5),
    ('INS','CANCEL',    N'Cancel the estimate',                            N'ยกเลิกใบประเมิน',                  6)
) AS s (CodeKind, Code, NameEn, NameTh, SortNo)
ON t.CodeKind = s.CodeKind AND t.Code = s.Code
WHEN NOT MATCHED THEN INSERT (CodeKind, Code, NameEn, NameTh, SortNo)
     VALUES (s.CodeKind, s.Code, s.NameEn, s.NameTh, s.SortNo);
GO

/* ---- รหัส RPR / DMG / CMP ไม่ได้อยู่ในไฟล์นี้ ----
   เป็นรายการมาตรฐาน ISO 9897 จาก ONE EDI Appendix II จำนวนมาก
   (วิธีซ่อม 73 · ลักษณะเสียหาย 98 · ชิ้นส่วน 809 รหัส)
   แยกไปอยู่ไฟล์  MnR_Codes_ISO9897.sql  ให้รันต่อจากไฟล์นี้
---- */
/* ===========================================================================
   8) MnR_ApiKey — key สำหรับเรียก API (api_mnr.ashx) แยกตามผู้เรียก
      ถ้าไม่อยากใช้ตารางนี้ ตั้ง appSettings "MnRApiKey" ใน web.config ก็ได้
   =========================================================================== */
IF OBJECT_ID('Report.dbo.MnR_ApiKey', 'U') IS NULL
BEGIN
    CREATE TABLE Report.dbo.MnR_ApiKey
    (
        ApiKeyId   int IDENTITY(1,1) NOT NULL CONSTRAINT PK_MnRApiKey PRIMARY KEY,
        ClientName nvarchar(100) NOT NULL,
        ApiKey     varchar(128)  NOT NULL,
        /* Scope: READ = อ่านได้เท่านั้น, WRITE = คีย์/แก้ได้, ADMIN = สร้างไฟล์/ส่ง EDI ได้ */
        Scope      varchar(10)   NOT NULL CONSTRAINT DF_MnRKey_Sc DEFAULT ('READ'),
        IsActive   bit           NOT NULL CONSTRAINT DF_MnRKey_Act DEFAULT (1),
        LastUsed   datetime      NULL,
        CreateUser varchar(100)  NULL,
        CreateDate datetime      NULL CONSTRAINT DF_MnRKey_CD DEFAULT (GETDATE())
    );
    CREATE UNIQUE INDEX UX_MnRApiKey_Key ON Report.dbo.MnR_ApiKey (ApiKey);
END
GO

/* ===========================================================================
   9) MnR_Running — เลขรันของใบประเมินและ batch (รันต่อ depot ต่อปี)
      ใช้ UPDATE..OUTPUT แถวเดียวเพื่อกันคนคีย์พร้อมกันได้เลขซ้ำ
   =========================================================================== */
IF OBJECT_ID('Report.dbo.MnR_Running', 'U') IS NULL
BEGIN
    CREATE TABLE Report.dbo.MnR_Running
    (
        RunKey   varchar(40) NOT NULL CONSTRAINT PK_MnRRunning PRIMARY KEY,
        LastNo   int         NOT NULL CONSTRAINT DF_MnRRun_No DEFAULT (0),
        UpdateDate datetime  NULL
    );
END
GO

/* ===========================================================================
   10) vw_MnR_Monitor — มุมมองเดียวที่หน้า Monitor และ API ใช้ร่วมกัน
   =========================================================================== */
/* DROP VIEW / CREATE VIEW ใส่ชื่อฐานข้อมูลนำหน้าไม่ได้ (Msg 166)
   ต้องอาศัย USE [Report] ที่หัวไฟล์ แล้วอ้างแค่ dbo.xxx */
IF OBJECT_ID('Report.dbo.vw_MnR_Monitor', 'V') IS NOT NULL
    DROP VIEW dbo.vw_MnR_Monitor;
GO
CREATE VIEW dbo.vw_MnR_Monitor
AS
SELECT
    RTRIM(h.EstimateNo)                                   AS EstimateNo,
    ISNULL(h.RevisionNo, '0')                              AS RevisionNo,
    RTRIM(ISNULL(h.ContainerPrefix,'')) +
    RTRIM(ISNULL(h.ContainerNo,''))                        AS ContainerNo,
    RTRIM(ISNULL(h.OperatorCode,''))                       AS OperatorCode,
    RTRIM(ISNULL(h.GateInNo,''))                           AS GateInNo,
    h.EstimateDate,
    RTRIM(ISNULL(h.IsoSizeType,''))                        AS IsoSizeType,
    ISNULL(h.EdiStatus, 'NEW')                             AS EdiStatus,
    RTRIM(ISNULL(h.EdiBatchNo,''))                         AS EdiBatchNo,
    h.EdiSentDate,
    h.EdiAckDate,
    h.EdiMessage,
    ISNULL(h.AmtTotal, 0)                                  AS AmtTotal,
    ISNULL(h.BaseCurrency, 'THB')                          AS BaseCurrency,
    /* ใบประเมินที่อนุมัติแล้วเท่านั้นที่ควรถูกส่งออก EDI */
    CASE WHEN ISNULL(h.Approve,'') IN ('Y','1','T') THEN 1 ELSE 0 END AS IsApproved,
    (SELECT COUNT(*) FROM Report.dbo.EstimateD d
      WHERE d.EstimateNo = h.EstimateNo)                   AS LineCount,
    /* ผู้รับเหมาเจ้าของใบ — ใช้แบ่งสิทธิ์การมองเห็นในหน้า Monitor/EOR
       normalize ให้เป็นตัวพิมพ์ใหญ่ไม่มีช่องว่างท้าย เพื่อให้เทียบตรงเสมอ */
    UPPER(RTRIM(ISNULL(h.SubCode,'')))                     AS SubCode,
    RTRIM(ISNULL(h.CreateUser,''))                         AS CreateUser,
    h.CreateDate,
    ISNULL(h.SourceApp, 'LEGACY')                          AS SourceApp
FROM Report.dbo.EstimateH h;
GO

/* ===========================================================================
   11) ช่องที่หน้าคีย์แบบ SeaOnline ต้องใช้
       อ้างอิงจากหน้าจอ Estimate of Repairs ของ ONE ที่ใช้งานจริง
       เรียงตามลำดับที่ปรากฏบนหน้าจอ เพื่อให้เทียบกับของจริงได้ง่าย
   =========================================================================== */

/* ---- หัวใบ: ข้อมูลตัวตู้เพิ่มเติม ---- */
IF COL_LENGTH('Report.dbo.EstimateH', 'MachineryMaker') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD MachineryMaker varchar(40) NULL;
GO
IF COL_LENGTH('Report.dbo.EstimateH', 'MachineryModel') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD MachineryModel varchar(40) NULL;
GO
IF COL_LENGTH('Report.dbo.EstimateH', 'Grading') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD Grading varchar(10) NULL;
GO
/* เลขใบรับรอง CSC — คนละช่องกับ CscReexam ที่เก็บ ACEP หรือ MM/YY */
IF COL_LENGTH('Report.dbo.EstimateH', 'CscNo') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD CscNo varchar(20) NULL;
GO
/* Depot Pays Portion — ส่วนที่ลานออกเอง */
IF COL_LENGTH('Report.dbo.EstimateH', 'DppAmount') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD DppAmount decimal(14,2) NULL;
GO
IF COL_LENGTH('Report.dbo.EstimateH', 'DppCurrency') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD DppCurrency varchar(3) NULL;
GO
IF COL_LENGTH('Report.dbo.EstimateH', 'Carrier') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD Carrier varchar(35) NULL;
GO
/* วัสดุตัวตู้ (เช่น SK = steel) — WESTIM field 57 MATERIAL */
IF COL_LENGTH('Report.dbo.EstimateH', 'MaterialCode') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD MaterialCode varchar(2) NULL;
GO
/* สภาพ/ตำแหน่งตอนเข้าลาน เช่น Empty Position */
IF COL_LENGTH('Report.dbo.EstimateH', 'GateInType') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD GateInType varchar(30) NULL;
GO

/* ---- หัวใบ: On Hire / Off Hire ---- */
IF COL_LENGTH('Report.dbo.EstimateH', 'OnHireAt') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD OnHireAt varchar(35) NULL;
GO
IF COL_LENGTH('Report.dbo.EstimateH', 'OnHireDate') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD OnHireDate datetime NULL;
GO
IF COL_LENGTH('Report.dbo.EstimateH', 'OffHireAt') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD OffHireAt varchar(35) NULL;
GO
IF COL_LENGTH('Report.dbo.EstimateH', 'OffHireDate') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD OffHireDate datetime NULL;
GO

/* ---- หัวใบ: วันที่เพิ่มเติม ---- */
IF COL_LENGTH('Report.dbo.EstimateH', 'LatestEstimateDate') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD LatestEstimateDate datetime NULL;
GO
IF COL_LENGTH('Report.dbo.EstimateH', 'CompletionDate') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD CompletionDate datetime NULL;
GO

/* ---- หัวใบ: รูปบังคับ 2 ใบต่อ 1 ใบประเมิน ----
   รูปหน้าตู้ ใช้ยืนยันว่าเป็นตู้ใบที่ประเมินจริง
   รูปป้าย CSC ใช้ยืนยันอายุตู้และวันตรวจ ซึ่งเป็นค่าที่ EDI บังคับส่ง
   เก็บเป็น path ใต้ share เดียวกับรูปงานอื่นของลาน ไม่เก็บไฟล์ลงฐานข้อมูล */
/* ---------------------------------------------------------------------------
   EstimateH.SubCode — ผู้รับเหมาที่เป็นเจ้าของใบ

   ใช้แบ่งสิทธิ์การมองเห็น: ผู้รับเหมาเห็นเฉพาะใบของตัวเอง ส่วนคนที่
   Login.SubCode = 'KRC' เห็นทุกใบ ค่านี้เขียนจาก Session("Code_Sub")
   ตอนบันทึกใบใหม่ และห้ามให้ฝั่งเบราว์เซอร์ส่งมาทับ

   ใบที่ SubCode เป็น NULL จะเห็นได้เฉพาะ KRC — ตั้งใจให้ปลอดภัยไว้ก่อน
   ดีกว่าเดาเจ้าของผิดแล้วให้ผู้รับเหมาเห็นใบของรายอื่น
   --------------------------------------------------------------------------- */
IF COL_LENGTH('Report.dbo.EstimateH', 'SubCode') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD SubCode nvarchar(20) NULL;
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes
                WHERE name = 'IX_EstimateH_SubCode'
                  AND object_id = OBJECT_ID('Report.dbo.EstimateH'))
    CREATE INDEX IX_EstimateH_SubCode
        ON Report.dbo.EstimateH (SubCode, EstimateDate);
GO

/* ย้อนเติมใบเก่าจากคนที่คีย์ — เทียบ CreateUser กับตาราง Login
   ใบที่เทียบไม่ได้ (คนลาออก / ชื่อไม่ตรง) ปล่อย NULL ไว้ = KRC เห็นคนเดียว
   รันซ้ำได้ เพราะแตะเฉพาะแถวที่ยังว่าง */
IF COL_LENGTH('Report.dbo.Login', 'SubCode') IS NOT NULL
BEGIN
    UPDATE h
       SET h.SubCode = LTRIM(RTRIM(l.SubCode))
      FROM Report.dbo.EstimateH h
      JOIN Report.dbo.Login l
        ON UPPER(LTRIM(RTRIM(l.UserName))) = UPPER(LTRIM(RTRIM(h.CreateUser)))
     WHERE ISNULL(h.SubCode, '') = ''
       AND ISNULL(l.SubCode, '') <> '';
END
GO
IF COL_LENGTH('Report.dbo.EstimateH', 'PhotoFront') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD PhotoFront nvarchar(300) NULL;
GO
IF COL_LENGTH('Report.dbo.EstimateH', 'PhotoCsc') IS NULL
    ALTER TABLE Report.dbo.EstimateH ADD PhotoCsc nvarchar(300) NULL;
GO

/* ---- บรรทัดซ่อม ---- */
/* ช่อง Part บนหน้าจอ เป็นกลุ่มของ Component (Door / Panel / Rail & Post ...)
   เก็บไว้เพื่อให้เปิดใบเดิมมาแก้แล้วตัวเลือกชั้นแรกกลับมาถูก
   ไม่ได้ส่งไป EDI — EDI รับแค่ Component 3 ตัวอักษร */
IF COL_LENGTH('Report.dbo.EstimateD', 'PartName') IS NULL
    ALTER TABLE Report.dbo.EstimateD ADD PartName varchar(40) NULL;
GO

/* DamageType เดิมกว้าง 2 ตัวอักษร แต่รหัสจริงที่ ONE ใช้บนหน้าจอคือ
   DMG / W/T / I/R / CLE ซึ่งยาว 3 ตัว ต้องขยายก่อน ไม่งั้นค่าถูกตัดเงียบ ๆ */
IF COL_LENGTH('Report.dbo.EstimateD', 'DamageType') < 4
    ALTER TABLE Report.dbo.EstimateD ALTER COLUMN DamageType varchar(4) NULL;
GO

/* ===========================================================================
   12) รหัส Part / Category ของ Component
       Appendix II ให้ Component มา 3 คอลัมน์: รหัส, ชื่อ, Part, Category
       Part ใช้ทำตัวเลือกชั้นแรกบนหน้าคีย์ (809 รหัสเลื่อนหาไม่ไหว
       เลือก Part ก่อนเหลือ 5-111 รหัส) Category ใช้กรองตามชนิดตู้
       (Container สำหรับตู้แห้ง / Reefer สำหรับตู้เย็น)
   =========================================================================== */
IF COL_LENGTH('Report.dbo.MnR_Code', 'PartName') IS NULL
    ALTER TABLE Report.dbo.MnR_Code ADD PartName varchar(40) NULL;
GO
IF COL_LENGTH('Report.dbo.MnR_Code', 'CategoryName') IS NULL
    ALTER TABLE Report.dbo.MnR_Code ADD CategoryName varchar(20) NULL;
GO
/* ---- คีย์หลักต้องรวม PartName ด้วย ----
   ตอนแรกตั้ง PK ไว้ที่ (CodeKind, Code) โดยคิดว่ารหัสชิ้นส่วนไม่ซ้ำ ซึ่งผิด
   ของจริงใน Appendix II ชิ้นส่วนเดียวกันอยู่ได้หลาย Part เช่น
       FAN  Fan        อยู่ทั้ง Condenser และ Evapolator
       BNG  Bearing    อยู่ทั้ง Compressor, Condenser, Evapolator
       APS  Air pressure switch   อยู่ทั้ง Door และ Regu Control
   รวม 809 แถวมีรหัสไม่ซ้ำ 758 รหัส = ซ้ำกัน 51 แถว
   ถ้าตัดให้เหลือรหัสละแถว คนที่เลือก Part = Evapolator จะหา FAN ไม่เจอ
   เพราะมันถูกเก็บไว้ใต้ Condenser — ตัวเลือกสองชั้นจะใช้งานไม่ได้จริง
   จึงต้องให้ (CodeKind, Code, PartName) เป็นคีย์แทน */
/* ลำดับสำคัญมาก และต้องเป็นลำดับนี้เท่านั้น
     1) เติมค่าว่างแทน NULL
     2) ลบ index ที่อ้างคอลัมน์นี้ทิ้งก่อน  <-- ถ้าข้ามจะได้ Msg 5074
        "The index 'IX_MnRCode_Part' is dependent on column 'PartName'"
        เพราะ index ถูกสร้างไว้แล้วตั้งแต่รันไฟล์รุ่นก่อน
     3) แก้คอลัมน์เป็น NOT NULL   <-- ถ้าข้ามจะได้ Msg 8111 ตอนสร้าง PK
        "Cannot define PRIMARY KEY constraint on nullable column"
     4) สร้าง PK ใหม่
     5) สร้าง index กลับคืน */

/* 1) */
IF COL_LENGTH('Report.dbo.MnR_Code', 'PartName') IS NOT NULL
    UPDATE Report.dbo.MnR_Code SET PartName = '' WHERE PartName IS NULL;
GO

/* 2) */
IF EXISTS (SELECT 1 FROM Report.sys.indexes
           WHERE name = 'IX_MnRCode_Part'
             AND object_id = OBJECT_ID('Report.dbo.MnR_Code'))
    DROP INDEX IX_MnRCode_Part ON Report.dbo.MnR_Code;
GO

/* 3) */
IF EXISTS (SELECT 1 FROM Report.sys.columns
           WHERE object_id = OBJECT_ID('Report.dbo.MnR_Code')
             AND name = 'PartName' AND is_nullable = 1)
    ALTER TABLE Report.dbo.MnR_Code ALTER COLUMN PartName varchar(40) NOT NULL;
GO

/* 3.1) ค่า default ของ PartName
   ALTER COLUMN ... NOT NULL ไม่ได้แถม default มาให้ ต้องเพิ่มเอง
   ไม่งั้นคำสั่ง seed ทุกชุดที่ไม่ได้ระบุ PartName (UOM / LF / LP / LOC / INS / TYP / ACC)
   จะพังด้วย "Cannot insert the value NULL into column 'PartName'"
   ตารางที่สร้างใหม่มี default นี้อยู่แล้วจาก CREATE TABLE */
IF NOT EXISTS (SELECT 1 FROM Report.sys.default_constraints
               WHERE parent_object_id = OBJECT_ID('Report.dbo.MnR_Code')
                 AND name = 'DF_MnRCode_Part')
    ALTER TABLE Report.dbo.MnR_Code
        ADD CONSTRAINT DF_MnRCode_Part DEFAULT ('') FOR PartName;
GO

/* 4) คีย์หลัก
   ⚠ ต้องรับมือ 3 สถานะ ไม่ใช่แค่ 2
       ก. ยังไม่มี PK เลย        <-- เกิดจริงมาแล้ว: รอบก่อน DROP สำเร็จแต่ ADD ล้ม
                                     (ตอนนั้นคอลัมน์ยังเป็น NULL ได้ -> Msg 8111)
                                     ตารางเลยค้างอยู่แบบไม่มี PK
       ข. มี PK แต่ยังไม่รวม PartName
       ค. มี PK ที่ถูกต้องแล้ว   <-- ไม่ต้องทำอะไร
   ของเดิมเช็คแค่ "ถ้ามี PK อยู่" จึงข้ามสถานะ ก. ไปเงียบ ๆ แล้ว PK ไม่เกิดสักที */
DECLARE @pkExists bit = CASE WHEN EXISTS (
            SELECT 1 FROM Report.sys.key_constraints
            WHERE name = 'PK_MnRCode' AND parent_object_id = OBJECT_ID('Report.dbo.MnR_Code')
        ) THEN 1 ELSE 0 END;

DECLARE @pkHasPart bit = CASE WHEN EXISTS (
            SELECT 1
            FROM Report.sys.index_columns ic
            JOIN Report.sys.indexes i ON i.object_id = ic.object_id AND i.index_id = ic.index_id
            JOIN Report.sys.columns  c ON c.object_id = ic.object_id AND c.column_id = ic.column_id
            WHERE i.name = 'PK_MnRCode'
              AND i.object_id = OBJECT_ID('Report.dbo.MnR_Code')
              AND c.name = 'PartName'
        ) THEN 1 ELSE 0 END;

IF @pkExists = 1 AND @pkHasPart = 0
BEGIN
    ALTER TABLE Report.dbo.MnR_Code DROP CONSTRAINT PK_MnRCode;
    SET @pkExists = 0;
    PRINT N'ลบคีย์หลักเดิมของ MnR_Code ที่ยังไม่รวม PartName';
END

IF @pkExists = 0
BEGIN
    ALTER TABLE Report.dbo.MnR_Code
        ADD CONSTRAINT PK_MnRCode PRIMARY KEY (CodeKind, Code, PartName);
    PRINT N'สร้างคีย์หลัก PK_MnRCode (CodeKind, Code, PartName) แล้ว';
END
GO

/* 5) */
IF NOT EXISTS (SELECT 1 FROM Report.sys.indexes
               WHERE name = 'IX_MnRCode_Part'
                 AND object_id = OBJECT_ID('Report.dbo.MnR_Code'))
    CREATE NONCLUSTERED INDEX IX_MnRCode_Part
        ON Report.dbo.MnR_Code (CodeKind, PartName) WHERE CodeKind = 'CMP';
GO

/* ===========================================================================
   13) ประเภทสาเหตุ — ใช้รหัสตามที่ ONE แสดงบนหน้าจอจริง
       ของเดิมผมตั้งเอง (DM/WT/IM/CL) ซึ่งไม่ตรงกับที่คนคีย์เห็นในระบบ ONE
       ตัวนี้เป็นตัวตัดสินว่ายอดบรรทัดไปรวมช่องไหนในแถวสรุป
       (Damage / Wear Tear / Improper / Cleaning)
   =========================================================================== */
DELETE FROM Report.dbo.MnR_Code WHERE CodeKind = 'TYP';
GO
INSERT INTO Report.dbo.MnR_Code (CodeKind, Code, NameEn, NameTh, SortNo) VALUES
    ('TYP', 'DMG', N'Damage',          N'ความเสียหาย',        1),
    ('TYP', 'W/T', N'Wear Tear',       N'เสื่อมสภาพตามการใช้', 2),
    ('TYP', 'I/R', N'Improper Repair', N'ซ่อมมาไม่ถูกวิธี',    3),
    ('TYP', 'CLE', N'Cleaning',        N'ทำความสะอาด',        4);
GO

/* ===========================================================================
   14) ผู้รับผิดชอบค่าใช้จ่าย (ช่อง Account บนหน้าจอ)
       ตรงกับช่อง PTY_RSPONS ของ EDI และเป็นตัวแบ่งกลุ่มยอดที่หัวไฟล์
   =========================================================================== */
MERGE Report.dbo.MnR_Code AS t
USING (VALUES
    ('ACC','O',N'Owner',     N'เจ้าของตู้ / สายเรือ', 1),
    ('ACC','U',N'User',      N'ผู้เช่า',             2),
    ('ACC','I',N'Insurance', N'ประกัน',              3),
    ('ACC','D',N'Depot',     N'ลานตู้',              4),
    ('ACC','S',N'Surveyor',  N'ผู้สำรวจ',            5),
    ('ACC','X',N'Other',     N'อื่น ๆ',              6)
) AS s (CodeKind, Code, NameEn, NameTh, SortNo)
ON t.CodeKind = s.CodeKind AND t.Code = s.Code
WHEN NOT MATCHED THEN INSERT (CodeKind, Code, NameEn, NameTh, SortNo)
     VALUES (s.CodeKind, s.Code, s.NameEn, s.NameTh, s.SortNo);
GO

/* ===========================================================================
   15) โฟลเดอร์เก็บรูปของงาน M&R
   =========================================================================== */
/* ===========================================================================
   ค่าตั้งการส่งอีเมล

   ONE รับไฟล์ EDI ทางอีเมลอย่างเดียว (ONE_EDI_GUIDE_v101 ข้อ 4.1)
   และต้องส่งจาก "Data Upload Email Address" ที่ลงทะเบียนไว้เท่านั้น
   อีเมลจากที่อยู่อื่น ONE จะไม่รับ

   แยกเป็น 3 เรื่องที่คนละความหมายกัน อย่าเอามาปนกัน
     SmtpHost/Port/User/Password   เซิร์ฟเวอร์ที่ใช้ "ส่ง" — เรื่องเทคนิค
     SenderEmail                   ที่อยู่ที่ขึ้นเป็นผู้ส่ง — ต้องตรงกับที่ลงทะเบียนกับ ONE
     UploadEmail / ReportEmail     ที่อยู่ปลายทางของ ONE
   =========================================================================== */
IF COL_LENGTH('Report.dbo.MnR_EdiConfig', 'SmtpHost') IS NULL
    ALTER TABLE Report.dbo.MnR_EdiConfig ADD SmtpHost varchar(120) NULL;
GO
IF COL_LENGTH('Report.dbo.MnR_EdiConfig', 'SmtpPort') IS NULL
    ALTER TABLE Report.dbo.MnR_EdiConfig ADD SmtpPort int NULL;
GO
IF COL_LENGTH('Report.dbo.MnR_EdiConfig', 'SmtpUser') IS NULL
    ALTER TABLE Report.dbo.MnR_EdiConfig ADD SmtpUser varchar(200) NULL;
GO
IF COL_LENGTH('Report.dbo.MnR_EdiConfig', 'SmtpPassword') IS NULL
    ALTER TABLE Report.dbo.MnR_EdiConfig ADD SmtpPassword varchar(300) NULL;
GO
IF COL_LENGTH('Report.dbo.MnR_EdiConfig', 'SmtpSsl') IS NULL
    ALTER TABLE Report.dbo.MnR_EdiConfig ADD SmtpSsl bit NOT NULL CONSTRAINT DF_MnRCfg_Ssl DEFAULT (1);
GO
/* ที่อยู่ผู้ส่ง — ต้องเป็นอีเมลเดียวกับที่ลงทะเบียน Data Upload ไว้กับ ONE */
IF COL_LENGTH('Report.dbo.MnR_EdiConfig', 'SenderEmail') IS NULL
    ALTER TABLE Report.dbo.MnR_EdiConfig ADD SenderEmail nvarchar(200) NULL;
GO
IF COL_LENGTH('Report.dbo.MnR_EdiConfig', 'SenderName') IS NULL
    ALTER TABLE Report.dbo.MnR_EdiConfig ADD SenderName nvarchar(120) NULL;
GO
/* ปลายทางสำหรับไฟล์ EDI — ONE ให้ส่งเข้ากล่องของ SeaOnline */
IF COL_LENGTH('Report.dbo.MnR_EdiConfig', 'DataMailTo') IS NULL
    ALTER TABLE Report.dbo.MnR_EdiConfig ADD DataMailTo nvarchar(300) NULL;
GO
IF COL_LENGTH('Report.dbo.MnR_EdiConfig', 'MailCc') IS NULL
    ALTER TABLE Report.dbo.MnR_EdiConfig ADD MailCc nvarchar(300) NULL;
GO
/* รูปแบบหัวเรื่อง
   ไฟล์ EDI : คู่มือไม่ได้บังคับรูปแบบ ใส่ให้อ่านออกว่าเป็นไฟล์อะไรของลานไหน
   รูป      : ข้อ 4.1 บังคับ "รหัสผู้ขาย"-"เลขใบประเมิน"-"เลขบรรทัด"
              เช่น AABBBXYZA-100323-1   ห้ามใส่อย่างอื่นเพิ่ม ระบบของ ONE อ่านจากหัวเรื่องนี้ */
IF COL_LENGTH('Report.dbo.MnR_EdiConfig', 'SubjectData') IS NULL
    ALTER TABLE Report.dbo.MnR_EdiConfig ADD SubjectData nvarchar(200) NULL;
GO
IF COL_LENGTH('Report.dbo.MnR_EdiConfig', 'SubjectPhoto') IS NULL
    ALTER TABLE Report.dbo.MnR_EdiConfig ADD SubjectPhoto nvarchar(200) NULL;
GO

/* ค่าตั้งต้นของ ONE */
UPDATE Report.dbo.MnR_EdiConfig
   SET SubjectData  = ISNULL(NULLIF(LTRIM(RTRIM(ISNULL(SubjectData, ''))), ''),
                             N'ONE EDI Registration {DEPOT}'),
       SubjectPhoto = ISNULL(NULLIF(LTRIM(RTRIM(ISNULL(SubjectPhoto, ''))), ''),
                             N'{DEPOT}-{EST}-{LINE}'),
       SmtpPort     = ISNULL(SmtpPort, 587)
 WHERE OperatorCode = 'ONE';
GO
IF COL_LENGTH('Report.dbo.MnR_EdiConfig', 'PhotoPath') IS NULL
    ALTER TABLE Report.dbo.MnR_EdiConfig ADD PhotoPath nvarchar(300) NULL;
GO
IF COL_LENGTH('Report.dbo.MnR_EdiConfig', 'PhotoUrlBase') IS NULL
    ALTER TABLE Report.dbo.MnR_EdiConfig ADD PhotoUrlBase nvarchar(300) NULL;
GO
UPDATE Report.dbo.MnR_EdiConfig
SET PhotoPath = N'\\krc-nt1\EIR\MnR\'
WHERE PhotoPath IS NULL;
GO
/* ===========================================================================
   16) ตรวจผลการติดตั้ง
       ที่ผ่านมาไฟล์นี้ PRINT ว่า "เรียบร้อย" แม้มีคำสั่งล้มเหลวกลางทาง
       เพราะ PRINT อยู่ batch สุดท้ายซึ่งรันได้เสมอ บล็อกนี้ตรวจของจริงทุกตัว
       ถ้ามีอะไรขาด จะ RAISERROR ให้เห็นชัด ไม่ปล่อยให้เข้าใจผิดว่าสำเร็จ
   =========================================================================== */
/* ===========================================================================
   17) MnR_Tariff — ตารางราคามาตรฐานต่อแผล

   ที่มาของข้อมูลตั้งต้น: ใบที่ลานเคยคีย์จริง 521 บรรทัด จาก 156 ใบ
   (Dev\MnR\Tariff\*.csv) สรุปเป็นราคาต่อแผลด้วยวิธีนับเสียงข้างมาก

   สองเรื่องที่ต้องทำก่อนสรุป ไม่งั้นตารางจะเพี้ยน
     1) ชั่วโมงในใบเก่ามีทั้งค่าเต็มและค่าหลังลด 10% ปนกัน
        (เช่น FPP BR SN 60x120 มีทั้ง 2.00 และ 1.80)
        ตารางนี้เก็บ "ค่าเต็ม" เสมอ ส่วนการลด 10% ให้ระบบคิดตอนคีย์
     2) บรรทัด NR (ชั่วโมง 0 ค่าวัสดุ 0) ไม่ใช่ราคาจริง ต้องตัดออกก่อนนับ

   EquipKind แยก DRY / REEFER — ข้อมูลตั้งต้นเป็นตู้แห้งทั้งหมด
   ตาราง REEFER จึงเริ่มจากว่าง แล้วโตจากการคีย์งานจริง
   =========================================================================== */
IF OBJECT_ID('Report.dbo.MnR_Tariff', 'U') IS NULL
BEGIN
    CREATE TABLE Report.dbo.MnR_Tariff
    (
        TariffId     int IDENTITY(1,1) NOT NULL CONSTRAINT PK_MnRTariff PRIMARY KEY,
        /* DRY = ตู้แห้ง · REEFER = ตู้เย็น */
        EquipKind    varchar(10)   NOT NULL CONSTRAINT DF_MnRTrf_Kind DEFAULT ('DRY'),
        OperatorCode varchar(10)   NULL,        /* ว่าง = ใช้ได้ทุกสายเรือ */
        PartName     varchar(40)   NULL,
        CompCode     varchar(10)   NOT NULL,
        DamageCode   varchar(10)   NOT NULL,
        RepairCode   varchar(10)   NOT NULL,
        /* ขนาดแผล 0 = ไม่ระบุขนาด (รายการเหมา) */
        Lenght       decimal(10,2) NOT NULL CONSTRAINT DF_MnRTrf_Len DEFAULT (0),
        Width        decimal(10,2) NOT NULL CONSTRAINT DF_MnRTrf_Wid DEFAULT (0),
        Qty          int           NOT NULL CONSTRAINT DF_MnRTrf_Qty DEFAULT (1),
        /* ชั่วโมงเต็ม ยังไม่หัก 10% */
        StdHours     decimal(10,2) NOT NULL CONSTRAINT DF_MnRTrf_Hr  DEFAULT (0),
        StdMaterial  decimal(14,2) NOT NULL CONSTRAINT DF_MnRTrf_Mat DEFAULT (0),
        /* นับว่าเจอในใบเก่ากี่ครั้ง ใช้บอกความน่าเชื่อถือของราคา
           แถวที่คนเพิ่มเองทีหลังเป็น 0 */
        SourceCount  int           NOT NULL CONSTRAINT DF_MnRTrf_Src DEFAULT (0),
        TariffRef    varchar(20)   NULL,        /* เลขข้อในคู่มือ เช่น 9.26 */
        Remark       nvarchar(300) NULL,
        IsActive     bit           NOT NULL CONSTRAINT DF_MnRTrf_Act DEFAULT (1),
        CreateUser   varchar(100)  NULL,
        CreateDate   datetime      NULL CONSTRAINT DF_MnRTrf_CD DEFAULT (GETDATE()),
        UpdateUser   varchar(100)  NULL,
        UpdateDate   datetime      NULL
    );

    /* คีย์ค้นหาตอนคีย์ใบ — ต้องหาเจอเร็วเพราะยิงทุกครั้งที่เปลี่ยนช่อง */
    CREATE UNIQUE INDEX UX_MnRTariff_Key ON Report.dbo.MnR_Tariff
        (EquipKind, CompCode, DamageCode, RepairCode, Lenght, Width, Qty);
    CREATE INDEX IX_MnRTariff_Cmp ON Report.dbo.MnR_Tariff (CompCode, IsActive);
END
GO

/* ข้อมูลราคาตั้งต้น 217 รายการอยู่ในไฟล์แยก รันต่อจากไฟล์นี้
   sqlcmd -S <server> -d Report -i MnR_Tariff_Seed.sql */

DECLARE @missing nvarchar(2000) = N'';

/* ---- ตาราง / view ที่ต้องมี ---- */
IF OBJECT_ID('Report.dbo.MnR_EdiConfig',    'U') IS NULL SET @missing += N'MnR_EdiConfig, ';
IF OBJECT_ID('Report.dbo.MnR_EdiBatch',     'U') IS NULL SET @missing += N'MnR_EdiBatch, ';
IF OBJECT_ID('Report.dbo.MnR_EdiBatchItem', 'U') IS NULL SET @missing += N'MnR_EdiBatchItem, ';
IF OBJECT_ID('Report.dbo.MnR_EdiGateIn',    'U') IS NULL SET @missing += N'MnR_EdiGateIn, ';
IF OBJECT_ID('Report.dbo.MnR_EdiLog',       'U') IS NULL SET @missing += N'MnR_EdiLog, ';
IF OBJECT_ID('Report.dbo.MnR_Code',         'U') IS NULL SET @missing += N'MnR_Code, ';
IF OBJECT_ID('Report.dbo.MnR_ApiKey',       'U') IS NULL SET @missing += N'MnR_ApiKey, ';
IF OBJECT_ID('Report.dbo.MnR_Running',      'U') IS NULL SET @missing += N'MnR_Running, ';
IF OBJECT_ID('Report.dbo.vw_MnR_Monitor',   'V') IS NULL SET @missing += N'vw_MnR_Monitor, ';

/* ---- คอลัมน์ที่ขาดไม่ได้ ตัวแทนของแต่ละชุดที่เพิ่ม ---- */
IF COL_LENGTH('Report.dbo.EstimateH', 'IsoSizeType')    IS NULL SET @missing += N'EstimateH.IsoSizeType, ';
IF COL_LENGTH('Report.dbo.EstimateH', 'EdiStatus')      IS NULL SET @missing += N'EstimateH.EdiStatus, ';
IF COL_LENGTH('Report.dbo.EstimateH', 'OneInstruction') IS NULL SET @missing += N'EstimateH.OneInstruction, ';
IF COL_LENGTH('Report.dbo.EstimateH', 'AmtTotal')       IS NULL SET @missing += N'EstimateH.AmtTotal, ';
IF COL_LENGTH('Report.dbo.EstimateH', 'GateInDate')     IS NULL SET @missing += N'EstimateH.GateInDate, ';
IF COL_LENGTH('Report.dbo.EstimateD', 'UnitOfMeasure')  IS NULL SET @missing += N'EstimateD.UnitOfMeasure, ';
IF COL_LENGTH('Report.dbo.EstimateD', 'DamageType')     IS NULL SET @missing += N'EstimateD.DamageType, ';
IF COL_LENGTH('Report.dbo.MnR_EdiConfig', 'UploadEmail') IS NULL SET @missing += N'MnR_EdiConfig.UploadEmail, ';
IF COL_LENGTH('Report.dbo.MnR_EdiConfig', 'PhotoPath')   IS NULL SET @missing += N'MnR_EdiConfig.PhotoPath, ';
IF COL_LENGTH('Report.dbo.MnR_EdiConfig', 'SmtpHost')    IS NULL SET @missing += N'MnR_EdiConfig.SmtpHost, ';
IF COL_LENGTH('Report.dbo.MnR_EdiConfig', 'SenderEmail') IS NULL SET @missing += N'MnR_EdiConfig.SenderEmail, ';
IF COL_LENGTH('Report.dbo.MnR_EdiConfig', 'SubjectPhoto')IS NULL SET @missing += N'MnR_EdiConfig.SubjectPhoto, ';
IF COL_LENGTH('Report.dbo.EstimateH', 'Remark')          IS NULL SET @missing += N'EstimateH.Remark, ';
IF COL_LENGTH('Report.dbo.EstimateH', 'SubCode')         IS NULL SET @missing += N'EstimateH.SubCode, ';
IF COL_LENGTH('Report.dbo.EstimateH', 'PhotoFront')      IS NULL SET @missing += N'EstimateH.PhotoFront, ';
IF COL_LENGTH('Report.dbo.EstimateD', 'PartName')        IS NULL SET @missing += N'EstimateD.PartName, ';
IF COL_LENGTH('Report.dbo.MnR_Code', 'PartName')         IS NULL SET @missing += N'MnR_Code.PartName, ';

/* ---- รูปร่างของคีย์ ไม่ใช่แค่ว่าคอลัมน์มีอยู่ ----
   รอบก่อนไฟล์ขึ้นว่า "ติดตั้งครบทุกตัว" ทั้งที่การเปลี่ยนคีย์ล้มเหลว
   เพราะบล็อกนี้ตรวจแค่ว่าคอลัมน์มีไหม ไม่ได้ตรวจว่าคีย์ถูกเปลี่ยนแล้วจริง
   ต้องตรวจให้ตรงกับสิ่งที่ขั้นตอนนั้นตั้งใจทำ ไม่ใช่ตรวจของที่ใกล้เคียง */
IF NOT EXISTS (SELECT 1
               FROM Report.sys.index_columns ic
               JOIN Report.sys.indexes i ON i.object_id = ic.object_id AND i.index_id = ic.index_id
               JOIN Report.sys.columns c ON c.object_id = ic.object_id AND c.column_id = ic.column_id
               WHERE i.name = 'PK_MnRCode'
                 AND i.object_id = OBJECT_ID('Report.dbo.MnR_Code')
                 AND c.name = 'PartName')
    SET @missing += N'คีย์หลัก PK_MnRCode ยังไม่รวม PartName, ';

IF EXISTS (SELECT 1 FROM Report.sys.columns
           WHERE object_id = OBJECT_ID('Report.dbo.MnR_Code')
             AND name = 'PartName' AND is_nullable = 1)
    SET @missing += N'MnR_Code.PartName ยังเป็น NULL ได้, ';

IF NOT EXISTS (SELECT 1 FROM Report.sys.default_constraints
               WHERE parent_object_id = OBJECT_ID('Report.dbo.MnR_Code')
                 AND name = 'DF_MnRCode_Part')
    SET @missing += N'ค่า default ของ MnR_Code.PartName, ';

IF LEN(@missing) > 0
BEGIN
    SET @missing = LEFT(@missing, LEN(@missing) - 1);
    RAISERROR(N'ติดตั้งไม่ครบ — ยังขาด: %s', 16, 1, @missing);
END
ELSE
BEGIN
    PRINT N'MnR_Schema.sql — ติดตั้งครบทุกตัว';
    /* สรุปให้เห็นว่าได้อะไรไปแล้ว */
    SELECT N'รหัสในตาราง MnR_Code' AS [รายการ], CodeKind, COUNT(*) AS [จำนวน]
    FROM Report.dbo.MnR_Code
    GROUP BY CodeKind
    ORDER BY CodeKind;

    SELECT N'ค่าตั้ง EDI' AS [รายการ], OperatorCode, DepotCode, Transport, IsActive
    FROM Report.dbo.MnR_EdiConfig;

    PRINT N'ขั้นต่อไป: รัน MnR_Codes_ISO9897.sql เพื่อลงรหัสมาตรฐาน ISO 9897';
END
GO
