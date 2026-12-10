/* ============================================================================
   MnR_GateIn_Schema.sql — ตารางกันการออกไฟล์ GATEIN ซ้ำ

   ใช้กับหน้า MnR_GateIn.aspx : ออกไฟล์ GATEIN ให้ตู้ที่
       Dcms.dbo.ContainerStatusD.AVStatus = 'Y'
   โดยใช้ AVDateTime เป็นวันที่งานเสร็จ

   ★ หัวใจของไฟล์นี้คือ PRIMARY KEY (GateInNo, ContainerNo)
     "ห้ามออกซ้ำ" ถูกบังคับที่ชั้นฐานข้อมูล ไม่ใช่แค่ชั้นหน้าจอ
     สองคนกดพร้อมกันคนละเครื่อง คนที่สอง insert ไม่ผ่านเอง
     ถ้ากันแค่ด้วยการ SELECT ก่อนแล้วค่อย INSERT จะมีช่องว่างระหว่างสองคำสั่ง
     ที่ทั้งคู่เห็นว่า "ยังไม่เคยส่ง" แล้วส่งซ้ำทั้งคู่

   รันซ้ำได้ ไม่ทำอะไรถ้ามีตารางอยู่แล้ว
   ============================================================================ */

USE Report;
GO

SET NOCOUNT ON;

IF OBJECT_ID('Report.dbo.MnR_EdiGateIn', 'U') IS NULL
BEGIN
    CREATE TABLE Report.dbo.MnR_EdiGateIn
    (
        /* เลข Gate-In + เลขตู้เต็ม (prefix+number) = ตู้ "ครั้งที่เข้าลานนี้" 1 ใบ
           ตู้ใบเดียวกันเข้าลานใหม่รอบหน้าได้เลข Gate-In ใหม่ จึงส่ง GATEIN ได้อีก
           ซึ่งถูกต้อง — ที่ห้ามคือส่งซ้ำของ "รอบเดิม" */
        GateInNo     varchar(40)  NOT NULL,
        ContainerNo  varchar(20)  NOT NULL,
        OperatorCode varchar(10)  NULL,
        BatchNo      varchar(30)  NULL,
        SentDate     datetime     NOT NULL
                     CONSTRAINT DF_MnRGateIn_SD DEFAULT (GETDATE()),
        SentUser     varchar(100) NULL,
        Remark       nvarchar(300) NULL,
        CONSTRAINT PK_MnREdiGateIn PRIMARY KEY (GateInNo, ContainerNo)
    );

    /* ใช้ตอนเปิดหน้ารายการ : ไล่ดูว่าช่วงนี้ส่งอะไรไปแล้วบ้าง */
    CREATE INDEX IX_MnREdiGateIn_Batch ON Report.dbo.MnR_EdiGateIn (BatchNo);
    CREATE INDEX IX_MnREdiGateIn_Date  ON Report.dbo.MnR_EdiGateIn (SentDate DESC);

    PRINT N'สร้างตาราง Report.dbo.MnR_EdiGateIn แล้ว';
END
ELSE
BEGIN
    PRINT N'มีตาราง Report.dbo.MnR_EdiGateIn อยู่แล้ว ไม่ได้แก้อะไร';
END
GO

/* ============================================================================
   ตรวจว่าใช้งานได้
   ============================================================================ */
SELECT COUNT(*) AS RowsNow FROM Report.dbo.MnR_EdiGateIn;
GO

/* ============================================================================
   ถ้าต้องถอนให้ส่งใหม่ได้ (เช่นส่งผิดรอบ) — ลบเฉพาะตู้ที่ต้องการ
   ★ ลบแถวนี้ = อนุญาตให้ออกไฟล์ GATEIN ของตู้นั้นได้อีกครั้ง
     ไฟล์เดิมที่ส่งไปแล้วไม่ได้ถูกเรียกคืน สายเรือจะได้รับสองรอบ

       DELETE FROM Report.dbo.MnR_EdiGateIn
       WHERE GateInNo = 'W1-2610-0597' AND ContainerNo = 'TRLU7478489';

   ถอนทั้ง batch :

       DELETE FROM Report.dbo.MnR_EdiGateIn WHERE BatchNo = 'GATEIN-20261209-0007';
       UPDATE Report.dbo.MnR_EdiBatch SET Status = 'VOID'
       WHERE BatchNo = 'GATEIN-20261209-0007';
   ============================================================================ */
