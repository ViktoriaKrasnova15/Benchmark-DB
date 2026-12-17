-- для проверки прогоняла каждый запрос отдельно через query tool в pgAdmin 4
-- оба добавления должны сохраниться
BEGIN;
INSERT INTO documents (format, original_text, reference_translation) 
VALUES ('plain', 'новый документ', 'новый перевод') RETURNING id;
-- подставить реальный id для проверки (мне вернулся 3 при прогоне)
INSERT INTO translations (document_id, model_id, translated_text, inference_time_ms)
VALUES (3, 1, 'Перевод', 500);
COMMIT; -- Query returned successfully in 89 msec.

-- ошибка на второй вставке, откатятся оба изменения
BEGIN;
INSERT INTO documents (format, original_text, reference_translation) 
VALUES ('plain', 'документ с ошибкой', 'перевод с ошибкой') RETURNING id;
-- подставить реальный id для проверки (мне вернулся 4 при прогоне)
INSERT INTO translations (document_id, model_id, translated_text, inference_time_ms)
VALUES (4, 999, 'Перевод', 500); -- ожидается ошибка, нет модели с индексом 999
ROLLBACK; -- ошибка и роллбэк

-- роллбэк если два человека одновременно пытаются вставить уникальное значение - разные значения метрики для конкретной метрики конкретного перевода
-- первый
BEGIN;
INSERT INTO evaluations (translation_id, metric_name, score) 
VALUES (2, 'chrF', 95.0);

-- второй
BEGIN;
INSERT INTO evaluations (translation_id, metric_name, score) 
VALUES (2, 'chrF', 97.0); 
ROLLBACK;

-- автоматический роллбэк при ошибке триггера
BEGIN;
INSERT INTO evaluations (translation_id, metric_name, score) 
VALUES (2, 'COMET', 999); 
ROLLBACK;