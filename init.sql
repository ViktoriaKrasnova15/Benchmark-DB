-- создаем роли
DO $$ -- чтобы выполнить команду только 1 раз
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'bench_admin') THEN
        CREATE ROLE bench_admin LOGIN PASSWORD 'admin123';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'evaluator') THEN
        CREATE ROLE evaluator LOGIN PASSWORD 'eval123';
    END IF;
END 
$$;

-- создаем таблицы

-- документы
CREATE TABLE documents (
    id SERIAL PRIMARY KEY,
    format VARCHAR(20) NOT NULL CHECK (format IN ('html', 'xml', 'json', 'markdown', 'plain')),
    original_text TEXT NOT NULL,
    reference_translation TEXT
);

-- модели
CREATE TABLE models (
    id SERIAL PRIMARY KEY,
    name VARCHAR(50) NOT NULL UNIQUE,
    provider VARCHAR(50) NOT NULL,
    model_type VARCHAR(20) CHECK (model_type IN ('LLM', 'NMT', 'Hybrid')),
    size_mb NUMERIC,
    description TEXT -- не знаем, какие доп параметры могут быть у моделей, храним как описания
);

-- переводы
CREATE TABLE translations (
    id SERIAL PRIMARY KEY,
    document_id INT REFERENCES documents(id) ON DELETE CASCADE, -- если удалим текст из таблицы с документами, то удалим все соответсвующие переводы
    model_id INT REFERENCES models(id) ON DELETE RESTRICT, -- если хотим удалить модель из таблицы моделей, сначала проверим, что модели не приписан ни один перевод
    translated_text TEXT NOT NULL,
    inference_time_ms INT,
    UNIQUE(document_id, model_id)
);

-- значения метрик
-- диапазоны метрик - от 0 до 1 или от 0 до 100, точность сохраняем до 4 знаков после запятой
CREATE TABLE evaluations (
    id SERIAL PRIMARY KEY,
    translation_id INT REFERENCES translations(id) ON DELETE CASCADE, -- если удалим перевод, то удалим и все его метрики
    metric_name VARCHAR(20) NOT NULL CHECK (metric_name IN ('BLEU', 'chrF', 'COMET', 'BERTScore')),
    score NUMERIC(8,4) NOT NULL,
    UNIQUE(translation_id, metric_name) -- у одного перевода только одно значение метрики каждого типа
);

-- индексы для ускорения поиска
CREATE INDEX idx_doc_format ON documents(format);
CREATE INDEX idx_trans_model ON translations(model_id);

-- разделение прав по ролям
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO bench_admin;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO evaluator;
GRANT INSERT ON evaluations TO evaluator;

-- создаем функцию проверки для триггера
CREATE OR REPLACE FUNCTION validate_score()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.metric_name IN ('BLEU', 'chrF') AND (NEW.score < 0 OR NEW.score > 100) THEN
        RAISE EXCEPTION 'Оценка % вне диапазона 0-100', NEW.score;
    END IF;
    IF NEW.metric_name IN ('COMET', 'BERTScore') AND (NEW.score < 0 OR NEW.score > 1) THEN
        RAISE EXCEPTION 'Оценка % вне диапазона 0-1', NEW.score;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- теперь сам триггер
CREATE TRIGGER trg_validate_score
BEFORE INSERT ON evaluations
FOR EACH ROW EXECUTE FUNCTION validate_score();

-- создаем процедуру добавления перевода
CREATE OR REPLACE PROCEDURE add_translation(
    p_doc_id INT, 
    p_model_id INT, 
    p_text TEXT, 
    p_time_ms INT
)
LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO translations (document_id, model_id, translated_text, inference_time_ms)
    VALUES (p_doc_id, p_model_id, p_text, p_time_ms);
    COMMIT;
END;
$$;

-- процедура добавления документа с проверкой на дубликах
CREATE OR REPLACE PROCEDURE add_document_safe(
    p_format VARCHAR,
    p_text TEXT,
    p_ref TEXT
)
LANGUAGE plpgsql AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM documents WHERE original_text = p_text) THEN
        RAISE EXCEPTION 'Документ с таким текстом уже существует в базе!';
    END IF;
    INSERT INTO documents (format, original_text, reference_translation)
    VALUES (p_format, p_text, p_ref);
    COMMIT;
END;
$$;

-- обычно считаем сразу все метрики для перевода, поэтому процедура добавления всех метрик
CREATE OR REPLACE PROCEDURE add_evaluation_batch(
    p_translation_id INT,
    p_bleu NUMERIC,
    p_chrf NUMERIC,
    p_comet NUMERIC,
    p_bert_score NUMERIC
)
LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO evaluations (translation_id, metric_name, score) VALUES
        (p_translation_id, 'BLEU', p_bleu),
        (p_translation_id, 'chrF', p_chrf),
        (p_translation_id, 'COMET', p_comet),
        (p_translation_id, 'BERTScore', p_bert_score);

    COMMIT;
END;
$$;

-- Заполним тестовыми данными: просто придуманные данные для проверки

-- просто добавим модели, нет процедуры
INSERT INTO models (name, provider, model_type, size_mb) VALUES
    ('GPT-4', 'OpenAI', 'LLM', 15000),
    ('DeepL', 'DeepL', 'NMT', 500),
    ('YandexGPT', 'Yandex', 'LLM', 7000);

-- церез процедуру добавим документы
CALL add_document_safe('html', '<h1>Hello World</h1><p>This is a test.</p>', '<h1>Привет мир</h1><p>Это тест.</p>');
CALL add_document_safe('xml', '<note><to>User</to><msg>Hi</msg></note>', '<note><to>Пользователь</to><msg>Привет</msg></note>');

-- через процедуру добавим переводы
CALL add_translation(1, 1, '<h1>Привет мир</h1><p>Это тест.</p>', 1200);
CALL add_translation(1, 2, '<h1>Здравствуй мир</h1><p>Это испытание.</p>', 450);
CALL add_translation(2, 1, '<note><to>Пользователь</to><msg>Привет</msg></note>', 800);

-- через процедуру добавим метрики
CALL add_evaluation_batch(1, 85.5, 88.2, 0.92, 0.95);
CALL add_evaluation_batch(2, 72.3, 75.1, 0.81, 0.87);
CALL add_evaluation_batch(3, 90.0, 91.5, 0.95, 0.97);

-- для проверки проверкой

-- пытаемся добавить дубликат документа
-- CALL add_document_safe('html', '<h1>Hello World</h1><p>This is a test.</p>', '<h1>Привет мир</h1><p>Это тест.</p>')

-- пытаемся добавить COMET вне диапазона
-- INSERT INTO evaluations (translation_id, metric_name, score) VALUES (1, 'COMET', 5.0)

-- пытаемся вставить документ невалидного формата
-- INSERT INTO documents (format, original_text, reference_translation) VALUES ('pdf', 'Текст', 'Перевод')