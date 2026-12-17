-- для проверки прогоняла каждый запрос отдельно через query tool в pgAdmin 4
-- достаем модель и текст перевода для html документов
SELECT d.format, m.name AS model_name, t.translated_text
FROM documents d, translations t, models m
WHERE d.id = t.document_id AND t.model_id = m.id AND d.format = 'html';

-- соединяем таблицу моделей и переводов для получения имени модели и времени инференса
SELECT t.id, m.name, t.inference_time_ms
FROM translations t
INNER JOIN models m ON t.model_id = m.id;

-- находим модели, у которых нет ни одного перевода
SELECT m.name, m.provider
FROM models m
LEFT JOIN translations t ON m.id = t.model_id
WHERE t.id IS NULL;

-- считаем средний BLEU для каждой модели и сортируем по убыванию
SELECT m.name, COUNT(e.id) AS eval_count, ROUND(AVG(e.score)::numeric, 2) AS avg_bleu
FROM models m
JOIN translations t ON m.id = t.model_id
JOIN evaluations e ON t.id = e.translation_id
WHERE e.metric_name = 'BLEU'
GROUP BY m.id, m.name
ORDER BY avg_bleu DESC;

-- находим модели со средним COMET > 0.8
SELECT m.name, AVG(e.score) AS avg_comet
FROM models m
JOIN translations t ON m.id = t.model_id
JOIN evaluations e ON t.id = e.translation_id
WHERE e.metric_name = 'COMET'
GROUP BY m.id, m.name
HAVING AVG(e.score) > 0.8;

-- id и формат текстов, у которых переводов больше, чем в среднем по базе - какие тесты тестировались чаще?
SELECT d.id, d.format
FROM documents d
JOIN translations t ON d.id = t.document_id
GROUP BY d.id, d.format
HAVING COUNT(t.id) > (SELECT AVG(cnt) FROM (SELECT COUNT(*) as cnt FROM translations GROUP BY document_id) as sub);

-- модель с самым высоким средним bleu
WITH model_scores AS (
    SELECT m.name, AVG(e.score) AS avg_score
    FROM models m
    JOIN translations t ON m.id = t.model_id
    JOIN evaluations e ON t.id = e.translation_id
    WHERE e.metric_name = 'BLEU'
    GROUP BY m.name
)
SELECT * FROM model_scores ORDER BY avg_score DESC LIMIT 1;

-- переводы, которые выполнялись дольше среднего времени
SELECT t.id, t.inference_time_ms
FROM translations t
WHERE t.inference_time_ms > (SELECT AVG(inference_time_ms) FROM translations);

-- ранжирует модели по BLEU для каждого формата документов
SELECT d.format, m.name AS model, AVG(e.score) AS avg_bleu,
       RANK() OVER (PARTITION BY d.format ORDER BY AVG(e.score) DESC) AS rank
FROM documents d
JOIN translations t ON d.id = t.document_id
JOIN evaluations e ON t.id = e.translation_id
JOIN models m ON t.model_id = m.id
WHERE e.metric_name = 'BLEU'
GROUP BY d.format, m.id, m.name;

-- проверка индексов

-- по формату документа
EXPLAIN ANALYZE
SELECT id, format, original_text
FROM documents
WHERE format = 'html'; -- увидела Bitmap Heap Scan

-- по id модели
EXPLAIN ANALYZE
SELECT id, document_id, translated_text
FROM translations
WHERE model_id = 1; -- увидела Bitmap Heap Scan