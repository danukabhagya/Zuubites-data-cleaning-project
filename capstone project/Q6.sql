
-- Create a list of months from Jan 2024 to Dec 2025
;WITH MonthList AS
(
    SELECT
        CAST('2024-01-01' AS DATE) AS MonthStart

    UNION ALL

    SELECT
        DATEADD(MONTH, 1, MonthStart)

    FROM MonthList

    WHERE MonthStart < '2025-12-01'
),

-- Calculate monthly delivered net revenue
MonthlySales AS
(
    SELECT
        DATEFROMPARTS(
            YEAR(o.[Clean Order Placed ]),
            MONTH(o.[Clean Order Placed ]),
            1
        ) AS MonthStart,

        SUM(
            COALESCE(
                TRY_CONVERT(DECIMAL(10,2), oi.[Qty clean]),
                1
            )
            *
            TRY_CONVERT(DECIMAL(12,2), oi.[Unit Price Clean])
            *
            (
                1 - COALESCE(
                    TRY_CONVERT(
                        DECIMAL(9,4),
                        NULLIF(LTRIM(RTRIM(o.[Discount Clean])), '')
                    ),
                    0
                )
            )
        ) AS NetRevenue

    FROM dbo.[Orders_raw$] AS o

    INNER JOIN dbo.['order_items_raw $'] AS oi
        ON LTRIM(RTRIM(o.[Order ID]))
         = LTRIM(RTRIM(oi.[Order ID]))

    WHERE LTRIM(RTRIM(o.[Status Clean])) = 'Delivered'

      AND o.[Clean Order Placed ] >= '2024-01-01'
      AND o.[Clean Order Placed ] < '2025-12-19'

    GROUP BY
        DATEFROMPARTS(
            YEAR(o.[Clean Order Placed ]),
            MONTH(o.[Clean Order Placed ]),
            1
        )
),

-- Include months with no sales
RevenueByMonth AS
(
    SELECT
        m.MonthStart,

        COALESCE(s.NetRevenue, 0) AS NetRevenue

    FROM MonthList AS m

    LEFT JOIN MonthlySales AS s
        ON m.MonthStart = s.MonthStart
),

-- Calculate previous month, previous year and moving average
RevenueChanges AS
(
    SELECT
        MonthStart,
        NetRevenue,

        LAG(NetRevenue, 1) OVER
        (
            ORDER BY MonthStart
        ) AS PreviousMonthRevenue,

        LAG(NetRevenue, 12) OVER
        (
            ORDER BY MonthStart
        ) AS SameMonthLastYearRevenue,

        ROW_NUMBER() OVER
        (
            ORDER BY MonthStart
        ) AS MonthNumber,

        AVG(NetRevenue) OVER
        (
            ORDER BY MonthStart
            ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
        ) AS MovingAverage

    FROM RevenueByMonth
)

-- Display the final results
SELECT
    MonthStart,

    YEAR(MonthStart) AS RevenueYear,

    DATENAME(MONTH, MonthStart) AS MonthName,

    CAST(
        NetRevenue AS DECIMAL(18,2)
    ) AS NetRevenue,

    CAST(
        PreviousMonthRevenue AS DECIMAL(18,2)
    ) AS PreviousMonthRevenue,

    CAST(
        NetRevenue - PreviousMonthRevenue
        AS DECIMAL(18,2)
    ) AS MonthOnMonthChange,

    CAST(
        100.0 * (NetRevenue - PreviousMonthRevenue)
        / NULLIF(PreviousMonthRevenue, 0)
        AS DECIMAL(10,2)
    ) AS MonthOnMonthChangePercent,

    CAST(
        SameMonthLastYearRevenue AS DECIMAL(18,2)
    ) AS SameMonthLastYearRevenue,

    CAST(
        NetRevenue - SameMonthLastYearRevenue
        AS DECIMAL(18,2)
    ) AS YearOnYearChange,

    CAST(
        100.0 * (NetRevenue - SameMonthLastYearRevenue)
        / NULLIF(SameMonthLastYearRevenue, 0)
        AS DECIMAL(10,2)
    ) AS YearOnYearChangePercent,

    CASE
        WHEN MonthNumber >= 3
        THEN CAST(MovingAverage AS DECIMAL(18,2))
        ELSE NULL
    END AS ThreeMonthMovingAverage,

    CASE
        WHEN MonthStart = '2025-12-01'
        THEN 'Partial month - data until 18 Dec 2025'
        ELSE 'Full month'
    END AS MonthStatus

FROM RevenueChanges

ORDER BY MonthStart

OPTION (MAXRECURSION 24);