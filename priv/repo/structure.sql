--
-- PostgreSQL database dump
--

\restrict igbyz0tgWS14t0wTSUfnB1WOn1IoT8XqzhDUDXlWd71aFucvGYDeZ2MxXI8uIdq

-- Dumped from database version 15.15 (Homebrew)
-- Dumped by pg_dump version 18.3

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: containers; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.containers (
    id bigint NOT NULL,
    kind character varying(255) NOT NULL,
    name character varying(255),
    inserted_at timestamp(0) without time zone NOT NULL,
    updated_at timestamp(0) without time zone NOT NULL
);


--
-- Name: containers_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.containers_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: containers_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.containers_id_seq OWNED BY public.containers.id;


--
-- Name: daily_schedules; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.daily_schedules (
    id bigint NOT NULL,
    day_id bigint NOT NULL,
    inserted_at timestamp(0) without time zone NOT NULL,
    updated_at timestamp(0) without time zone NOT NULL
);


--
-- Name: daily_schedules_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.daily_schedules_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: daily_schedules_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.daily_schedules_id_seq OWNED BY public.daily_schedules.id;


--
-- Name: day_tags; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.day_tags (
    day_id bigint NOT NULL,
    tag_id bigint NOT NULL
);


--
-- Name: days; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.days (
    id bigint NOT NULL,
    date date NOT NULL,
    day_of_week integer NOT NULL,
    week_id bigint NOT NULL,
    inserted_at timestamp(0) without time zone NOT NULL,
    updated_at timestamp(0) without time zone NOT NULL
);


--
-- Name: days_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.days_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: days_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.days_id_seq OWNED BY public.days.id;


--
-- Name: insertions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.insertions (
    id bigint NOT NULL,
    name character varying(255) NOT NULL,
    display_name character varying(255),
    day_id bigint NOT NULL,
    inserted_at timestamp(0) without time zone NOT NULL,
    updated_at timestamp(0) without time zone NOT NULL,
    container_id bigint NOT NULL
);


--
-- Name: named_lists_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.named_lists_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: named_lists_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.named_lists_id_seq OWNED BY public.insertions.id;


--
-- Name: quotes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.quotes (
    id bigint NOT NULL,
    text text,
    author character varying(255),
    week_id bigint NOT NULL,
    inserted_at timestamp(0) without time zone NOT NULL,
    updated_at timestamp(0) without time zone NOT NULL
);


--
-- Name: quotes_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.quotes_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: quotes_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.quotes_id_seq OWNED BY public.quotes.id;


--
-- Name: reflection_prompts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.reflection_prompts (
    id bigint NOT NULL,
    "position" integer NOT NULL,
    text text NOT NULL,
    week_id bigint NOT NULL,
    inserted_at timestamp(0) without time zone NOT NULL,
    updated_at timestamp(0) without time zone NOT NULL,
    only_tags character varying(255)[] DEFAULT ARRAY[]::character varying[] NOT NULL,
    except_tags character varying(255)[] DEFAULT ARRAY[]::character varying[] NOT NULL
);


--
-- Name: reflection_prompts_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.reflection_prompts_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: reflection_prompts_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.reflection_prompts_id_seq OWNED BY public.reflection_prompts.id;


--
-- Name: routines; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.routines (
    id bigint NOT NULL,
    "position" integer NOT NULL,
    name character varying(255) NOT NULL,
    daily_schedule_id bigint NOT NULL,
    inserted_at timestamp(0) without time zone NOT NULL,
    updated_at timestamp(0) without time zone NOT NULL,
    kind character varying(255) DEFAULT 'routine'::character varying NOT NULL,
    separator character varying(255),
    only_tags character varying(255)[] DEFAULT ARRAY[]::character varying[] NOT NULL,
    except_tags character varying(255)[] DEFAULT ARRAY[]::character varying[] NOT NULL,
    container_id bigint NOT NULL
);


--
-- Name: routines_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.routines_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: routines_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.routines_id_seq OWNED BY public.routines.id;


--
-- Name: schema_migrations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.schema_migrations (
    version bigint NOT NULL,
    inserted_at timestamp(0) without time zone
);


--
-- Name: tags; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.tags (
    id bigint NOT NULL,
    name character varying(255) NOT NULL,
    label character varying(255) NOT NULL,
    inserted_at timestamp(0) without time zone NOT NULL,
    updated_at timestamp(0) without time zone NOT NULL
);


--
-- Name: tags_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.tags_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: tags_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.tags_id_seq OWNED BY public.tags.id;


--
-- Name: tasks; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.tasks (
    id bigint NOT NULL,
    kind character varying(255) NOT NULL,
    text character varying(255),
    container_id bigint NOT NULL,
    parent_id bigint,
    order_key character varying(255) NOT NULL,
    important boolean DEFAULT false NOT NULL,
    appointment boolean DEFAULT false NOT NULL,
    core_task boolean DEFAULT false NOT NULL,
    highlight boolean DEFAULT false NOT NULL,
    only_insert character varying(255)[] DEFAULT ARRAY[]::character varying[] NOT NULL,
    only_tags character varying(255)[] DEFAULT ARRAY[]::character varying[] NOT NULL,
    except_tags character varying(255)[] DEFAULT ARRAY[]::character varying[] NOT NULL,
    tags character varying(255)[] DEFAULT ARRAY[]::character varying[] NOT NULL,
    short_name character varying(255),
    slot_name character varying(255),
    inserted_at timestamp(0) without time zone NOT NULL,
    updated_at timestamp(0) without time zone NOT NULL
);


--
-- Name: tasks_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.tasks_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: tasks_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.tasks_id_seq OWNED BY public.tasks.id;


--
-- Name: week_slots; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.week_slots (
    id bigint NOT NULL,
    week_id bigint NOT NULL,
    slot_type character varying(255) NOT NULL,
    "position" integer NOT NULL,
    inserted_at timestamp(0) without time zone NOT NULL,
    updated_at timestamp(0) without time zone NOT NULL,
    container_id bigint NOT NULL
);


--
-- Name: week_slots_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.week_slots_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: week_slots_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.week_slots_id_seq OWNED BY public.week_slots.id;


--
-- Name: weeks; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.weeks (
    id bigint NOT NULL,
    start_date date NOT NULL,
    end_date date NOT NULL,
    inserted_at timestamp(0) without time zone NOT NULL,
    updated_at timestamp(0) without time zone NOT NULL,
    config jsonb DEFAULT '{}'::jsonb,
    pdf_bytes bytea,
    pdf_cached_at timestamp(0) without time zone
);


--
-- Name: weeks_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.weeks_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: weeks_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.weeks_id_seq OWNED BY public.weeks.id;


--
-- Name: containers id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.containers ALTER COLUMN id SET DEFAULT nextval('public.containers_id_seq'::regclass);


--
-- Name: daily_schedules id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.daily_schedules ALTER COLUMN id SET DEFAULT nextval('public.daily_schedules_id_seq'::regclass);


--
-- Name: days id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.days ALTER COLUMN id SET DEFAULT nextval('public.days_id_seq'::regclass);


--
-- Name: insertions id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.insertions ALTER COLUMN id SET DEFAULT nextval('public.named_lists_id_seq'::regclass);


--
-- Name: quotes id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.quotes ALTER COLUMN id SET DEFAULT nextval('public.quotes_id_seq'::regclass);


--
-- Name: reflection_prompts id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.reflection_prompts ALTER COLUMN id SET DEFAULT nextval('public.reflection_prompts_id_seq'::regclass);


--
-- Name: routines id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.routines ALTER COLUMN id SET DEFAULT nextval('public.routines_id_seq'::regclass);


--
-- Name: tags id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tags ALTER COLUMN id SET DEFAULT nextval('public.tags_id_seq'::regclass);


--
-- Name: tasks id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tasks ALTER COLUMN id SET DEFAULT nextval('public.tasks_id_seq'::regclass);


--
-- Name: week_slots id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.week_slots ALTER COLUMN id SET DEFAULT nextval('public.week_slots_id_seq'::regclass);


--
-- Name: weeks id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weeks ALTER COLUMN id SET DEFAULT nextval('public.weeks_id_seq'::regclass);


--
-- Name: containers containers_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.containers
    ADD CONSTRAINT containers_pkey PRIMARY KEY (id);


--
-- Name: daily_schedules daily_schedules_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.daily_schedules
    ADD CONSTRAINT daily_schedules_pkey PRIMARY KEY (id);


--
-- Name: days days_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.days
    ADD CONSTRAINT days_pkey PRIMARY KEY (id);


--
-- Name: insertions named_lists_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.insertions
    ADD CONSTRAINT named_lists_pkey PRIMARY KEY (id);


--
-- Name: quotes quotes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.quotes
    ADD CONSTRAINT quotes_pkey PRIMARY KEY (id);


--
-- Name: reflection_prompts reflection_prompts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.reflection_prompts
    ADD CONSTRAINT reflection_prompts_pkey PRIMARY KEY (id);


--
-- Name: routines routines_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.routines
    ADD CONSTRAINT routines_pkey PRIMARY KEY (id);


--
-- Name: schema_migrations schema_migrations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.schema_migrations
    ADD CONSTRAINT schema_migrations_pkey PRIMARY KEY (version);


--
-- Name: tags tags_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tags
    ADD CONSTRAINT tags_pkey PRIMARY KEY (id);


--
-- Name: tasks tasks_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tasks
    ADD CONSTRAINT tasks_pkey PRIMARY KEY (id);


--
-- Name: week_slots week_slots_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.week_slots
    ADD CONSTRAINT week_slots_pkey PRIMARY KEY (id);


--
-- Name: weeks weeks_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weeks
    ADD CONSTRAINT weeks_pkey PRIMARY KEY (id);


--
-- Name: daily_schedules_day_id_index; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX daily_schedules_day_id_index ON public.daily_schedules USING btree (day_id);


--
-- Name: day_tags_day_id_index; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX day_tags_day_id_index ON public.day_tags USING btree (day_id);


--
-- Name: day_tags_day_id_tag_id_index; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX day_tags_day_id_tag_id_index ON public.day_tags USING btree (day_id, tag_id);


--
-- Name: day_tags_tag_id_index; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX day_tags_tag_id_index ON public.day_tags USING btree (tag_id);


--
-- Name: days_date_index; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX days_date_index ON public.days USING btree (date);


--
-- Name: days_week_id_index; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX days_week_id_index ON public.days USING btree (week_id);


--
-- Name: insertions_container_id_index; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX insertions_container_id_index ON public.insertions USING btree (container_id);


--
-- Name: named_lists_day_id_index; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX named_lists_day_id_index ON public.insertions USING btree (day_id);


--
-- Name: quotes_week_id_index; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX quotes_week_id_index ON public.quotes USING btree (week_id);


--
-- Name: reflection_prompts_week_id_index; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX reflection_prompts_week_id_index ON public.reflection_prompts USING btree (week_id);


--
-- Name: routines_container_id_index; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX routines_container_id_index ON public.routines USING btree (container_id);


--
-- Name: routines_daily_schedule_id_index; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX routines_daily_schedule_id_index ON public.routines USING btree (daily_schedule_id);


--
-- Name: tags_name_index; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX tags_name_index ON public.tags USING btree (name);


--
-- Name: tasks_container_id_index; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX tasks_container_id_index ON public.tasks USING btree (container_id);


--
-- Name: tasks_container_id_order_key_index; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX tasks_container_id_order_key_index ON public.tasks USING btree (container_id, order_key);


--
-- Name: tasks_parent_id_index; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX tasks_parent_id_index ON public.tasks USING btree (parent_id);


--
-- Name: week_slots_container_id_index; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX week_slots_container_id_index ON public.week_slots USING btree (container_id);


--
-- Name: week_slots_week_id_index; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX week_slots_week_id_index ON public.week_slots USING btree (week_id);


--
-- Name: weeks_start_date_index; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX weeks_start_date_index ON public.weeks USING btree (start_date);


--
-- Name: daily_schedules daily_schedules_day_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.daily_schedules
    ADD CONSTRAINT daily_schedules_day_id_fkey FOREIGN KEY (day_id) REFERENCES public.days(id) ON DELETE CASCADE;


--
-- Name: day_tags day_tags_day_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.day_tags
    ADD CONSTRAINT day_tags_day_id_fkey FOREIGN KEY (day_id) REFERENCES public.days(id) ON DELETE CASCADE;


--
-- Name: day_tags day_tags_tag_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.day_tags
    ADD CONSTRAINT day_tags_tag_id_fkey FOREIGN KEY (tag_id) REFERENCES public.tags(id) ON DELETE CASCADE;


--
-- Name: days days_week_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.days
    ADD CONSTRAINT days_week_id_fkey FOREIGN KEY (week_id) REFERENCES public.weeks(id) ON DELETE CASCADE;


--
-- Name: insertions insertions_container_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.insertions
    ADD CONSTRAINT insertions_container_id_fkey FOREIGN KEY (container_id) REFERENCES public.containers(id) ON DELETE CASCADE;


--
-- Name: insertions named_lists_day_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.insertions
    ADD CONSTRAINT named_lists_day_id_fkey FOREIGN KEY (day_id) REFERENCES public.days(id) ON DELETE CASCADE;


--
-- Name: quotes quotes_week_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.quotes
    ADD CONSTRAINT quotes_week_id_fkey FOREIGN KEY (week_id) REFERENCES public.weeks(id) ON DELETE CASCADE;


--
-- Name: reflection_prompts reflection_prompts_week_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.reflection_prompts
    ADD CONSTRAINT reflection_prompts_week_id_fkey FOREIGN KEY (week_id) REFERENCES public.weeks(id) ON DELETE CASCADE;


--
-- Name: routines routines_container_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.routines
    ADD CONSTRAINT routines_container_id_fkey FOREIGN KEY (container_id) REFERENCES public.containers(id) ON DELETE CASCADE;


--
-- Name: routines routines_daily_schedule_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.routines
    ADD CONSTRAINT routines_daily_schedule_id_fkey FOREIGN KEY (daily_schedule_id) REFERENCES public.daily_schedules(id) ON DELETE CASCADE;


--
-- Name: tasks tasks_container_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tasks
    ADD CONSTRAINT tasks_container_id_fkey FOREIGN KEY (container_id) REFERENCES public.containers(id) ON DELETE CASCADE;


--
-- Name: tasks tasks_parent_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tasks
    ADD CONSTRAINT tasks_parent_id_fkey FOREIGN KEY (parent_id) REFERENCES public.tasks(id) ON DELETE CASCADE;


--
-- Name: week_slots week_slots_container_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.week_slots
    ADD CONSTRAINT week_slots_container_id_fkey FOREIGN KEY (container_id) REFERENCES public.containers(id) ON DELETE CASCADE;


--
-- Name: week_slots week_slots_week_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.week_slots
    ADD CONSTRAINT week_slots_week_id_fkey FOREIGN KEY (week_id) REFERENCES public.weeks(id) ON DELETE CASCADE;


--
-- PostgreSQL database dump complete
--

\unrestrict igbyz0tgWS14t0wTSUfnB1WOn1IoT8XqzhDUDXlWd71aFucvGYDeZ2MxXI8uIdq

INSERT INTO public."schema_migrations" (version) VALUES (20260223000001);
INSERT INTO public."schema_migrations" (version) VALUES (20260223000002);
INSERT INTO public."schema_migrations" (version) VALUES (20260223000003);
INSERT INTO public."schema_migrations" (version) VALUES (20260223000004);
INSERT INTO public."schema_migrations" (version) VALUES (20260223000005);
INSERT INTO public."schema_migrations" (version) VALUES (20260223000006);
INSERT INTO public."schema_migrations" (version) VALUES (20260223000007);
INSERT INTO public."schema_migrations" (version) VALUES (20260223000008);
INSERT INTO public."schema_migrations" (version) VALUES (20260223000009);
INSERT INTO public."schema_migrations" (version) VALUES (20260223000010);
INSERT INTO public."schema_migrations" (version) VALUES (20260223000011);
INSERT INTO public."schema_migrations" (version) VALUES (20260223000012);
INSERT INTO public."schema_migrations" (version) VALUES (20260223000013);
INSERT INTO public."schema_migrations" (version) VALUES (20260223000014);
INSERT INTO public."schema_migrations" (version) VALUES (20260223000015);
INSERT INTO public."schema_migrations" (version) VALUES (20260223000016);
INSERT INTO public."schema_migrations" (version) VALUES (20260223000017);
INSERT INTO public."schema_migrations" (version) VALUES (20260223000018);
INSERT INTO public."schema_migrations" (version) VALUES (20260223000019);
INSERT INTO public."schema_migrations" (version) VALUES (20260223000020);
INSERT INTO public."schema_migrations" (version) VALUES (20260223000021);
INSERT INTO public."schema_migrations" (version) VALUES (20260223000022);
INSERT INTO public."schema_migrations" (version) VALUES (20260225000001);
INSERT INTO public."schema_migrations" (version) VALUES (20260225000002);
INSERT INTO public."schema_migrations" (version) VALUES (20260225000003);
INSERT INTO public."schema_migrations" (version) VALUES (20260226000001);
INSERT INTO public."schema_migrations" (version) VALUES (20260227000001);
INSERT INTO public."schema_migrations" (version) VALUES (20260301000001);
INSERT INTO public."schema_migrations" (version) VALUES (20260303000001);
INSERT INTO public."schema_migrations" (version) VALUES (20260303000002);
INSERT INTO public."schema_migrations" (version) VALUES (20260305000001);
INSERT INTO public."schema_migrations" (version) VALUES (20260306000001);
INSERT INTO public."schema_migrations" (version) VALUES (20260307000001);
