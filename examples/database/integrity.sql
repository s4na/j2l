SELECT CONCAT('[{"operation":"orders","rows":', COUNT(*),
              ',"distinctKeys":', COUNT(DISTINCT o.order_no),
              ',"linkedRows":', COUNT(c.id), '}]')
FROM j2l_orders o LEFT JOIN j2l_customers c ON c.id = o.customer_id;
