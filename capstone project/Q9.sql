
SET LANGUAGE English;
SET DATEFIRST 1;
-- 1. Calculate net revenue for each order

;WITH OrderRevenue AS
(
    SELECT
        oi.[Order ID] AS OrderID,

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
                        NULLIF(
                            LTRIM(RTRIM(o.[Discount Clean])),
                            ''
                        )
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
      AND o.[Clean Order Placed ] >= '2025-01-01'
      AND o.[Clean Order Placed ] < '2025-12-19'

    GROUP BY oi.[Order ID]
)

-- 2. Create one row per delivered order

SELECT
    o.[Order ID] AS OrderID,

    o.[Clean Order Placed ] AS OrderDate,

    CAST(
        DATEFROMPARTS(
            YEAR(o.[Clean Order Placed ]),
            MONTH(o.[Clean Order Placed ]),
            1
        ) AS DATE
    ) AS OrderMonth,

    DATENAME(
        MONTH,
        o.[Clean Order Placed ]
    ) AS MonthName,

    LTRIM(RTRIM(o.[Channel clean])) AS Channel,

    LTRIM(RTRIM(o.[Kitchen Clean])) AS Kitchen,

    DATEPART(
        WEEKDAY,
        o.[Clean Order Placed ]
    ) AS DayOfWeekNumber,

    DATENAME(
        WEEKDAY,
        o.[Clean Order Placed ]
    ) AS DayOfWeek,

    DATEPART(
        HOUR,
        o.[Clean Order Placed ]
    ) AS OrderHour,

    1 AS OrderCount,

    CAST(
        COALESCE(r.NetRevenue, 0)
        AS DECIMAL(18,2)
    ) AS NetRevenue,

    CASE
        WHEN o.[Clean Delivered At] IS NULL
          OR o.[Promised Mins] IS NULL
            THEN NULL

        WHEN DATEDIFF(
            MINUTE,
            o.[Clean Order Placed ],
            o.[Clean Delivered At]
        ) BETWEEN 0 AND o.[Promised Mins]
            THEN 1.0

        ELSE 0.0
    END AS OnTimeFlag,

    CASE
        WHEN o.[Clean Delivered At] IS NULL
          OR o.[Promised Mins] IS NULL
            THEN 'Cannot calculate'

        WHEN DATEDIFF(
            MINUTE,
            o.[Clean Order Placed ],
            o.[Clean Delivered At]
        ) BETWEEN 0 AND o.[Promised Mins]
            THEN 'On time'

        ELSE 'Late'
    END AS OnTimeStatus

FROM dbo.[Orders_raw$] AS o

LEFT JOIN OrderRevenue AS r
    ON o.[Order ID] = r.OrderID

WHERE LTRIM(RTRIM(o.[Status Clean])) = 'Delivered'

  AND o.[Clean Order Placed ] >= '2025-01-01'
  AND o.[Clean Order Placed ] < '2025-12-19'

ORDER BY
    o.[Clean Order Placed ];