/* ============================================================================
   MnR_Edi_Rollback.sql — ถอนการส่ง EDI ของเก่า เพื่อเจนไฟล์ใหม่

   ใช้เมื่อไหร่
     เจนไฟล์ไปแล้วทีละใบ (WESTIM ได้ 1 บรรทัดต่อไฟล์) แล้วอยากเจนใหม่
     โดยเลือกหลายตู้รวมเป็นไฟล์เดียว ใบที่ส่งแล้วจะหลุดจากคิว PENDING
     สคริปต์นี้ดึงมันกลับเข้าคิว

   ทำอะไร
     1) EstimateH : EdiStatus SENT -> QUEUED, ล้าง EdiBatchNo / EdiSentDate / EdiMessage
                    (IsApproved / Approve ไม่แตะ — ใบยังอนุมัติอยู่ จึงกลับเข้าคิวได้ทันที
                     เพราะคิว PENDING = IsApproved = 1 AND EdiStatus IN ('NEW','QUEUED','REJECT'))
     2) MnR_EdiBatch : Status -> 'VOID' (ค่าเริ่มต้น) หรือลบทิ้งถ้า @HardDelete = 1
     3) MnR_EdiLog : เพิ่มแถว Action = 'ROLLBACK' ต่อ 1 ใบ — ไม่ลบ log เก่าเด็ดขาด
     4) สำรองค่าเดิมของ EstimateH ลงตาราง MnR_EdiRollbackBak ก่อนแก้ทุกครั้ง

   วิธีใช้
     * @Apply = 0 = ดูผลล่วงหน้า ไม่แก้อะไรเลย  (โหมดปลอดภัย ควรรันอันนี้ก่อนเสมอ)
     * @Apply = 1 = ลงมือแก้จริง
       ⚠ ตอนนี้ไฟล์ตั้งไว้ที่ 1 ใช้เสร็จแล้วเปลี่ยนกลับเป็น 0 ด้วย
     * เลือกขอบเขตได้ 3 แบบ ใส่อย่างใดอย่างหนึ่งหรือหลายอย่างรวมกัน
         @BatchNos    = 'WESTIM-20261205-0003,WESTIMDT-20261205-0004'
         @EstimateNos = 'THLCHKRCA00004,THLCHKRCA00006'
         @FromDate / @ToDate = ช่วง BuildDate ของ batch
           เงื่อนไขคือ BuildDate >= @FromDate AND BuildDate < @ToDate
           อยากได้ทั้งวันที่ 8 ธ.ค. ต้องใส่ @ToDate = '2026-12-09'
           (ไม่ใช่ '2026-12-08' ไม่งั้นจะได้แค่ batch ที่สร้างตอนเที่ยงคืนตรง)
       ไม่ใส่อะไรเลย = ไม่ทำอะไร (กันการถอนทั้งระบบโดยไม่ตั้งใจ)

   ข้อควรระวัง
     * ใบที่ ONE ตอบรับแล้ว (EdiStatus = 'ACK' หรือ EdiAckDate ไม่ว่าง) จะถูก "ข้าม"
       เพราะถอนแล้วจะขัดกับสิ่งที่สายเรือยืนยันไปแล้ว ถ้าจำเป็นจริงตั้ง @ForceAck = 1
     * ไฟล์ .txt ที่เขียนไปแล้วและอีเมลที่ส่งไปแล้ว สคริปต์นี้ "ไม่" ย้อนคืนให้
       ดูวิธีเก็บไฟล์เก่าที่หมายเหตุท้ายไฟล์
     * MnR_Running (ตัวนับเลข batch) ไม่ต้องรีเซ็ต เลข batch ใหม่เดินต่อไม่ชนของเก่า
       และ FilePattern มี {HH}{mm}{ss} อยู่แล้ว ชื่อไฟล์ใหม่จึงไม่ทับไฟล์เดิม
   ============================================================================ */

/* ต้องอยู่ที่ฐาน Report ก่อน — ทุกที่ในสคริปต์ใช้ COLLATE DATABASE_DEFAULT
   ซึ่งแปลว่า "collation ของฐานที่กำลังใช้อยู่" ถ้ารันค้างอยู่ที่ Dcms หรือ master
   ค่านั้นจะเป็นของฐานอื่น และตารางที่สร้างใหม่จะได้ collation ไม่ตรงกับของเดิม */
USE Report;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

/* ───────────────────────── ตั้งค่าตรงนี้ ───────────────────────── */
DECLARE
    @BatchNos    varchar(4000) = NULL,          /* 'WESTIM-20261205-0003,WESTIMDT-...' */
    /* สภาพจริงตอน 2026-12-08 : ใบที่ส่งไปแล้วและควรดึงกลับมาเจนรวมใหม่
         THLCHKRCA00004 (FFAU6399009) SENT batch WESTIM/WESTIMDT-20261205-0003/0004
         THLCHKRCA00006 (NYKU4343964) SENT batch WESTIM/WESTIMDT-20261208-0001/0002
       ส่วน THLCHKRCA00005 (TCLU1658885) เป็น QUEUED อยู่แล้ว ไม่ต้องถอน
       ถอนสองใบนี้เสร็จจะมี 3 ใบในคิว เลือกรวมเจนเป็นไฟล์เดียวได้ */
    @EstimateNos varchar(4000) = 'THLCHKRCA00004,THLCHKRCA00006',
    @FromDate    datetime      = NULL,          /* ช่วง BuildDate ของ batch            */
    @ToDate      datetime      = NULL,
    @OperatorCode varchar(10)  = 'ONE',
    @HardDelete  bit           = 0,             /* 0 = VOID ไว้ดูประวัติ · 1 = ลบทิ้ง  */
    @ForceAck    bit           = 0,             /* 1 = ถอนใบที่ ONE ตอบรับแล้วด้วย     */
    /* ████ ตอนนี้ตั้งเป็น 1 = "แก้จริง" อยู่ ████
       รันแล้วข้อมูลเปลี่ยนทันที ใช้เสร็จแล้วเปลี่ยนกลับเป็น 0 ด้วย
       จะได้ไม่มีใครเผลอเปิดไฟล์นี้แล้วกด F5 โดยไม่ได้ตั้งใจ */
    @Apply       bit           = 1,             /* 0 = ดูผลล่วงหน้า · 1 = ลงมือแก้จริง */
    @ByUser      varchar(100)  = NULL,          /* NULL = ใช้ SUSER_SNAME()            */
    @Reason      nvarchar(300) = N'ถอนเพื่อเจนไฟล์ใหม่แบบรวมหลายตู้';
/* ──────────────────────────────────────────────────────────────── */

SET @ByUser = ISNULL(NULLIF(RTRIM(@ByUser), ''), SUSER_SNAME());

IF @BatchNos IS NULL AND @EstimateNos IS NULL AND @FromDate IS NULL AND @ToDate IS NULL
BEGIN
    RAISERROR(N'ไม่ได้ระบุขอบเขต — ใส่ @BatchNos หรือ @EstimateNos หรือ @FromDate/@ToDate อย่างน้อยหนึ่งอย่าง', 16, 1);
    RETURN;
END

/* ---- ตารางสำรองค่าเดิม สร้างครั้งเดียวแล้วสะสมทุกครั้งที่ถอน ---- */
IF OBJECT_ID('Report.dbo.MnR_EdiRollbackBak', 'U') IS NULL
    CREATE TABLE Report.dbo.MnR_EdiRollbackBak
    (
        BakId        bigint IDENTITY(1,1) NOT NULL
                     CONSTRAINT PK_MnREdiRbBak PRIMARY KEY,
        BakDate      datetime      NOT NULL CONSTRAINT DF_MnREdiRbBak_D DEFAULT (GETDATE()),
        BakUser      varchar(100)  COLLATE DATABASE_DEFAULT NULL,
        EstimateNo   varchar(15)   COLLATE DATABASE_DEFAULT NOT NULL,
        EdiStatus    varchar(10)   COLLATE DATABASE_DEFAULT NULL,
        EdiBatchNo   varchar(30)   COLLATE DATABASE_DEFAULT NULL,
        EdiSentDate  datetime      NULL,
        EdiAckDate   datetime      NULL,
        EdiMessage   nvarchar(500) COLLATE DATABASE_DEFAULT NULL,
        Reason       nvarchar(300) COLLATE DATABASE_DEFAULT NULL
    );

/* ---- แตกรายการที่คั่นด้วย comma เอง ไม่ใช้ STRING_SPLIT เพราะต้องรองรับ
        SQL Server รุ่นที่ compatibility level < 130 ด้วย ---- */
/* ⚠ COLLATE DATABASE_DEFAULT ที่คอลัมน์ตัวอักษรของ table variable ทุกตัว

   table variable อยู่ใน tempdb คอลัมน์ที่ไม่ระบุ collation จะได้ collation
   ของ tempdb (SQL_Latin1_General_CP1_CI_AS) ไม่ใช่ของฐาน Report (Thai_CI_AS)
   พอไป join หรือ IN กับคอลัมน์จริงจะได้
     Msg 468 "Cannot resolve the collation conflict between
              SQL_Latin1_General_CP1_CI_AS and Thai_CI_AS"
   และต้องใส่ COLLATE DATABASE_DEFAULT ที่ "ฝั่งคอลัมน์จริง" ในทุกการเทียบด้วย
   ใส่ข้างเดียวไม่พอ เพราะถ้าคอลัมน์จริงถูกสร้างด้วย collation ที่ไม่ใช่ค่า
   เริ่มต้นของฐาน มันจะยังชนอยู่ — บังคับทั้งสองฝั่งให้เป็นตัวเดียวกันจึงจบ */
DECLARE @BatList TABLE (BatchNo varchar(30) COLLATE DATABASE_DEFAULT PRIMARY KEY);
DECLARE @EstList TABLE (EstimateNo varchar(15) COLLATE DATABASE_DEFAULT PRIMARY KEY);

;WITH x AS (
    SELECT CAST('<r><i>' + REPLACE(ISNULL(@BatchNos, ''), ',', '</i><i>') + '</i></r>' AS xml) AS d
)
INSERT INTO @BatList (BatchNo)
SELECT DISTINCT v
FROM (SELECT LTRIM(RTRIM(n.value('.', 'varchar(30)'))) AS v
      FROM x CROSS APPLY x.d.nodes('/r/i') AS t(n)) q
WHERE v <> '';

;WITH y AS (
    SELECT CAST('<r><i>' + REPLACE(ISNULL(@EstimateNos, ''), ',', '</i><i>') + '</i></r>' AS xml) AS d
)
INSERT INTO @EstList (EstimateNo)
SELECT DISTINCT v
FROM (SELECT LTRIM(RTRIM(n.value('.', 'varchar(15)'))) AS v
      FROM y CROSS APPLY y.d.nodes('/r/i') AS t(n)) q
WHERE v <> '';

/* ---- 1) batch ที่เข้าข่าย ---- */
DECLARE @Bat TABLE
(
    BatchNo    varchar(30)   COLLATE DATABASE_DEFAULT PRIMARY KEY,
    RecordType varchar(10)   COLLATE DATABASE_DEFAULT,
    Status     varchar(10)   COLLATE DATABASE_DEFAULT,
    FileName   nvarchar(200) COLLATE DATABASE_DEFAULT,
    FilePath   nvarchar(400) COLLATE DATABASE_DEFAULT,
    LineCount  int,
    BuildDate  datetime
);

INSERT INTO @Bat (BatchNo, RecordType, Status, FileName, FilePath, LineCount, BuildDate)
SELECT b.BatchNo, b.RecordType, b.Status, b.FileName, b.FilePath, b.LineCount, b.BuildDate
FROM Report.dbo.MnR_EdiBatch b
WHERE b.IsTest = 0                                   /* ไฟล์ทดสอบไม่เคยแตะสถานะใบ */
  AND (@OperatorCode IS NULL
       OR b.OperatorCode COLLATE DATABASE_DEFAULT = @OperatorCode COLLATE DATABASE_DEFAULT)
  AND (
        b.BatchNo COLLATE DATABASE_DEFAULT IN (SELECT BatchNo FROM @BatList)
     OR b.BatchNo COLLATE DATABASE_DEFAULT IN
                     (SELECT i.BatchNo COLLATE DATABASE_DEFAULT
                      FROM Report.dbo.MnR_EdiBatchItem i
                      WHERE i.EstimateNo COLLATE DATABASE_DEFAULT
                            IN (SELECT EstimateNo FROM @EstList))
     OR ((@FromDate IS NOT NULL OR @ToDate IS NOT NULL)
          AND b.BuildDate >= ISNULL(@FromDate, '19000101')
          AND b.BuildDate <  ISNULL(@ToDate,   '99991231'))
      );

/* ---- 2) ใบประเมินที่อยู่ใน batch เหล่านั้น (+ ที่ระบุมาตรง ๆ)

   ตั้งใจดึง "ทุกใบที่อยู่ใน batch ที่เข้าข่าย" ไม่ใช่แค่ใบที่พิมพ์มาใน @EstimateNos
   เพราะ batch กำลังจะถูก VOID/ลบ ถ้าปล่อยเพื่อนร่วม batch ไว้เป็น SENT
   ใบนั้นจะชี้ไปที่ batch ที่ไม่มีอยู่แล้ว กลายเป็นใบที่ส่งไม่ได้และถอนไม่ได้
   ระบุมา 1 ใบจึงอาจได้คืนมาหลายใบ — ตารางดูผลล่วงหน้าบอกครบก่อนลงมือ    ---- */
DECLARE @Est TABLE
(
    EstimateNo  varchar(15)   COLLATE DATABASE_DEFAULT PRIMARY KEY,
    EdiStatus   varchar(10)   COLLATE DATABASE_DEFAULT,
    EdiBatchNo  varchar(30)   COLLATE DATABASE_DEFAULT,
    EdiSentDate datetime,
    EdiAckDate  datetime,
    EdiMessage  nvarchar(500) COLLATE DATABASE_DEFAULT,
    IsApproved  bit,
    Skip        nvarchar(40)  COLLATE DATABASE_DEFAULT NULL
);

INSERT INTO @Est (EstimateNo, EdiStatus, EdiBatchNo, EdiSentDate, EdiAckDate, EdiMessage, IsApproved)
SELECT RTRIM(h.EstimateNo),
       ISNULL(h.EdiStatus, 'NEW'), RTRIM(ISNULL(h.EdiBatchNo, '')),
       h.EdiSentDate, h.EdiAckDate, h.EdiMessage,
       CASE WHEN ISNULL(h.Approve, '') IN ('Y', '1', 'T') THEN 1 ELSE 0 END
FROM Report.dbo.EstimateH h
WHERE RTRIM(h.EstimateNo) COLLATE DATABASE_DEFAULT IN (
        SELECT i.EstimateNo COLLATE DATABASE_DEFAULT
        FROM Report.dbo.MnR_EdiBatchItem i
        WHERE i.BatchNo COLLATE DATABASE_DEFAULT IN (SELECT BatchNo FROM @Bat)
      UNION
        SELECT EstimateNo FROM @EstList
      );

/* เหตุผลที่ข้าม — ตรวจก่อนแก้ ไม่ใช่ปล่อยให้แก้แล้วค่อยรู้
   ข้อความเป็นภาษาไทย ต้องใส่ N'' นำหน้า ไม่งั้นตัวอักษรไทยกลายเป็น ? ทั้งหมด */
UPDATE @Est SET Skip = N'ONE ตอบรับแล้ว (ACK)'
WHERE @ForceAck = 0 AND (EdiStatus = 'ACK' OR EdiAckDate IS NOT NULL);

UPDATE @Est SET Skip = N'ยังไม่ได้ส่ง ไม่ต้องถอน'
WHERE Skip IS NULL AND EdiStatus NOT IN ('SENT', 'ACK');

/* ======================= ดูผลล่วงหน้า ======================= */
PRINT N'';
PRINT N'=== batch ที่เข้าข่าย ===';
SELECT BatchNo, RecordType, Status AS StatusNow,
       CASE WHEN @HardDelete = 1 THEN 'DELETE' ELSE 'VOID' END AS WillBe,
       LineCount, BuildDate, FileName
FROM @Bat
ORDER BY BuildDate DESC, BatchNo;

PRINT N'=== ใบประเมินที่เข้าข่าย ===';
SELECT EstimateNo, EdiStatus AS EdiStatusNow,
       CASE WHEN Skip IS NULL THEN N'QUEUED' ELSE N'— ไม่เปลี่ยน —' END AS EdiStatusNew,
       EdiBatchNo, EdiSentDate, IsApproved,
       ISNULL(Skip, N'จะถอนคืน') AS Note
FROM @Est
ORDER BY EstimateNo;

DECLARE @nBat int = (SELECT COUNT(*) FROM @Bat);
DECLARE @nEst int = (SELECT COUNT(*) FROM @Est WHERE Skip IS NULL);
DECLARE @nSkip int = (SELECT COUNT(*) FROM @Est WHERE Skip IS NOT NULL);

PRINT N'สรุป: batch ' + CAST(@nBat AS varchar(10))
    + N' · ใบที่จะถอน ' + CAST(@nEst AS varchar(10))
    + N' · ใบที่ข้าม ' + CAST(@nSkip AS varchar(10));

IF @Apply = 0
BEGIN
    PRINT N'';
    PRINT N'>>> @Apply = 0 — ยังไม่แก้อะไรเลย ตรวจตารางข้างบนแล้วตั้ง @Apply = 1 เพื่อลงมือจริง';
    RETURN;
END

IF @nEst = 0 AND @nBat = 0
BEGIN
    PRINT N'ไม่มีอะไรต้องถอน';
    RETURN;
END

/* ========================= ลงมือแก้จริง =========================
   ตัวนับประกาศไว้ข้างนอกก่อน แล้วค่อย SET ต่อท้ายคำสั่งแต่ละตัว
   ⚠ ห้ามเขียน DECLARE @x int = @@ROWCOUNT — ตัว DECLARE เองรีเซ็ต @@ROWCOUNT
     เป็น 0 ก่อนค่าจะถูกอ่าน แล้วจะได้ 0 ทุกครั้งแบบเงียบ ๆ */
DECLARE @updEst int = 0, @updBat int = 0, @delBat int = 0;

BEGIN TRY
    BEGIN TRANSACTION;

    /* 4) สำรองก่อน — ทำเป็นอย่างแรกในทรานแซกชัน ถ้าพลาดจะ rollback ไปพร้อมกัน */
    INSERT INTO Report.dbo.MnR_EdiRollbackBak
        (BakUser, EstimateNo, EdiStatus, EdiBatchNo, EdiSentDate, EdiAckDate, EdiMessage, Reason)
    SELECT @ByUser, e.EstimateNo, e.EdiStatus, e.EdiBatchNo,
           e.EdiSentDate, e.EdiAckDate, e.EdiMessage, @Reason
    FROM @Est e
    WHERE e.Skip IS NULL;

    /* 1) ดึงใบกลับเข้าคิว
          EdiAckDate / OneInstruction ไม่แตะ — เป็นสิ่งที่สายเรือส่งกลับมา
          ไม่ใช่สถานะฝั่งเรา ลบทิ้งแล้วตามรอยย้อนหลังไม่ได้ */
    UPDATE h
    SET h.EdiStatus   = 'QUEUED',
        h.EdiBatchNo  = NULL,
        h.EdiSentDate = NULL,
        h.EdiMessage  = NULL
    FROM Report.dbo.EstimateH h
    JOIN @Est e ON RTRIM(h.EstimateNo) COLLATE DATABASE_DEFAULT = e.EstimateNo
    WHERE e.Skip IS NULL;

    SET @updEst = @@ROWCOUNT;

    /* 3) log ต่อ 1 ใบ — ทำก่อนลบ batch เพราะยังต้องอ้างเลข batch เดิมได้ */
    INSERT INTO Report.dbo.MnR_EdiLog
        (Level, Action, OperatorCode, EstimateNo, BatchNo, Message, ByUser, SourceApp)
    SELECT 'WARN', 'ROLLBACK', @OperatorCode, e.EstimateNo, NULLIF(e.EdiBatchNo, ''),
           N'ถอนการส่ง EDI : ' + e.EdiStatus + N' -> QUEUED · ' + @Reason,
           @ByUser, 'SQL'
    FROM @Est e
    WHERE e.Skip IS NULL;

    /* 2) batch : VOID ไว้ดูประวัติ หรือลบทิ้งถ้าสั่ง */
    IF @HardDelete = 1
    BEGIN
        DELETE i
        FROM Report.dbo.MnR_EdiBatchItem i
        JOIN @Bat b ON b.BatchNo = i.BatchNo COLLATE DATABASE_DEFAULT;

        DELETE x
        FROM Report.dbo.MnR_EdiBatch x
        JOIN @Bat b ON b.BatchNo = x.BatchNo COLLATE DATABASE_DEFAULT;

        SET @delBat = @@ROWCOUNT;
    END
    ELSE
    BEGIN
        UPDATE x
        SET x.Status  = 'VOID',
            x.Message = LEFT(ISNULL(x.Message + N' | ', N'')
                           + N'VOID ' + CONVERT(varchar(19), GETDATE(), 120)
                           + N' โดย ' + @ByUser + N' : ' + @Reason, 1000)
        FROM Report.dbo.MnR_EdiBatch x
        JOIN @Bat b ON b.BatchNo = x.BatchNo COLLATE DATABASE_DEFAULT;

        SET @updBat = @@ROWCOUNT;
    END

    COMMIT TRANSACTION;

    PRINT N'';
    PRINT N'เสร็จแล้ว — ใบที่ถอนคืน ' + CAST(@updEst AS varchar(10))
        + N' · batch ที่ VOID ' + CAST(@updBat AS varchar(10))
        + N' · batch ที่ลบ ' + CAST(@delBat AS varchar(10));
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    PRINT N'ล้มเหลว ยกเลิกทั้งหมดแล้ว ไม่มีอะไรเปลี่ยน';
    THROW;
END CATCH
GO

/* ============================================================================
   ตรวจผลหลังรัน — ใบที่ถอนคืนต้องโผล่ในคิว PENDING
   ============================================================================ */
SELECT EstimateNo, ContainerNo, EdiStatus, EdiBatchNo, IsApproved, EstimateDate
FROM Report.dbo.vw_MnR_Monitor
WHERE IsApproved = 1 AND EdiStatus IN ('NEW', 'QUEUED', 'REJECT')
ORDER BY EstimateDate, EstimateNo;
GO

/* ============================================================================
   ถ้าถอนผิดใบ — คืนค่าเดิมจากตารางสำรอง
   ดูรอบที่ต้องการก่อน :
       SELECT BakId, BakDate, BakUser, EstimateNo, EdiStatus, EdiBatchNo, Reason
       FROM Report.dbo.MnR_EdiRollbackBak ORDER BY BakId DESC;
   แล้วคืนค่าเฉพาะรอบนั้น (แทน @BakDate ด้วยค่าที่เห็น) :

       UPDATE h
       SET h.EdiStatus   = k.EdiStatus,
           h.EdiBatchNo  = NULLIF(k.EdiBatchNo, ''),
           h.EdiSentDate = k.EdiSentDate,
           h.EdiMessage  = k.EdiMessage
       FROM Report.dbo.EstimateH h
       JOIN Report.dbo.MnR_EdiRollbackBak k
            ON RTRIM(h.EstimateNo) COLLATE DATABASE_DEFAULT = k.EstimateNo
       WHERE k.BakDate = '<BakDate ที่เห็น>';

       UPDATE Report.dbo.MnR_EdiBatch SET Status = 'MAILED'
       WHERE BatchNo IN (...)  -- เฉพาะที่ VOID ไว้ และต้อง @HardDelete = 0 ตอนถอน

   ============================================================================
   ไฟล์ .txt เก่าในโฟลเดอร์ขาออก — ย้ายเก็บเอง (ไม่เกี่ยวกับฐานข้อมูล)
   FolderPath  = \\krc-nt1\EIR\EDI\ONE\Out\
   ArchivePath = \\krc-nt1\EIR\EDI\ONE\Archive\

   PowerShell :
       $out = '\\krc-nt1\EIR\EDI\ONE\Out'
       $arc = Join-Path '\\krc-nt1\EIR\EDI\ONE\Archive' ('void-' + (Get-Date -f yyyyMMdd-HHmm))
       New-Item -ItemType Directory -Force $arc | Out-Null
       Get-ChildItem $out -Filter 'WESTIM*.txt' |
           Where-Object { $_.LastWriteTime -lt (Get-Date).Date } |
           Move-Item -Destination $arc

   ย้าย ไม่ลบ — ไฟล์ที่ส่งอีเมลไปแล้วคือหลักฐานว่าส่งอะไรไป
   ============================================================================ */
