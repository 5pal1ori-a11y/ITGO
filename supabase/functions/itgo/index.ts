// ITGO 잇고 공공데이터 중계 서버 (Supabase Edge Function)
//
//   GET /itgo/subway?line=2호선
//       서울 열린데이터광장 실시간 열차 위치. 같은 노선은 30초 동안(하루 호출 한도 1000건 때문) 캐시를 돌려준다.
//   GET /itgo/tago?op=GetStrtpntAlocFndTrainInfo&depPlaceId=..&arrPlaceId=..&depPlandTime=20261128
//       국토교통부 TAGO 열차정보(2026년 3월 바뀐 주소 1613000/TrainInfo). 시간표는 6시간, 도시·역 목록은 7일 캐시.
//   GET /itgo/exit?station=강남
//       국가철도공단 빠른하차 정보(B553766/inout/getFstExit). 잘 바뀌지 않아 7일 캐시. 필요한 칸만 추려 돌려준다.
//   GET /itgo/busantime?scode=95&day=1&updown=0
//       부산교통공사 열차시각표(B551542/trainTime/getTrainTime). 하루 전체(00~24시)를 받아 하루 동안 캐시한다.
//   GET /itgo/health
//
// 필요한 시크릿: SEOUL_SUBWAY_API_KEY, DATA_GO_KR_KEY (GitHub Actions가 넣는다)
// 인증키를 앱에 넣지 않고 서버에만 둔다. 앱 사용자가 늘어도 원본 API 호출 수는 캐시 주기에 묶인다.
// 공개 데이터만 중계하므로 로그인 없이 부를 수 있게 배포한다(--no-verify-jwt). 개인정보는 받지도 저장하지도 않는다.

const LINES = new Set([
  "1호선", "2호선", "3호선", "4호선", "5호선", "6호선", "7호선", "8호선", "9호선",
  "공항철도", "경의중앙선", "경춘선", "수인분당선", "신분당선", "경강선", "서해선", "GTX-A",
  "우이신설선", "신림선",
]);

const TAGO_OPS: Record<string, { params: string[]; ttl: number }> = {
  GetCtyCodeList: { params: [], ttl: 7 * 24 * 3600 },
  GetCtyAcctoTrainSttnList: { params: ["cityCode"], ttl: 7 * 24 * 3600 },
  GetStrtpntAlocFndTrainInfo: { params: ["depPlaceId", "arrPlaceId", "depPlandTime"], ttl: 6 * 3600 },
};

const SUBWAY_TTL = 30;
const EXIT_TTL = 7 * 24 * 3600;
const TIMETABLE_TTL = 24 * 3600;
const MAX_ENTRIES = 600;

type Entry = { at: number; status: number; body: string; ttl: number };
const cache = new Map<string, Entry>();
const inflight = new Map<string, Promise<Entry>>();

const json = (body: unknown, status = 200, maxAge = 0) =>
  new Response(typeof body === "string" ? body : JSON.stringify(body), {
    status,
    headers: {
      "content-type": "application/json; charset=utf-8",
      "cache-control": maxAge > 0 ? `public, max-age=${maxAge}` : "no-store",
    },
  });

/** 캐시가 신선하면 돌려주고, 아니면 한 번만 원본을 부른다(동시에 온 요청은 같은 결과를 기다린다). */
function cached(key: string, ttl: number, load: () => Promise<Entry>): Promise<Entry> {
  const hit = cache.get(key);
  if (hit && Date.now() - hit.at < ttl * 1000) return Promise.resolve(hit);
  const running = inflight.get(key);
  if (running) return running;
  const task = (async () => {
    try {
      const entry = await load();
      if (entry.status === 200) {
        cache.delete(key);
        cache.set(key, entry);
        while (cache.size > MAX_ENTRIES) cache.delete(cache.keys().next().value!);
        return entry;
      }
      return hit ?? entry; // 원본 오류면 지난 값이라도 돌려준다
    } catch (_) {
      return hit ?? { at: Date.now(), status: 502, ttl: 0, body: JSON.stringify({ code: "UPSTREAM", message: "원본 서버에 연결하지 못했어요" }) };
    } finally {
      inflight.delete(key);
    }
  })();
  inflight.set(key, task);
  return task;
}

const SLIM = ["trainNo", "statnNm", "statnTnm", "updnLine", "trainSttus", "directAt", "lstcarAt", "recptnDt"];

async function loadSubway(line: string): Promise<Entry> {
  const key = Deno.env.get("SEOUL_SUBWAY_API_KEY") ?? "";
  if (!key) return { at: Date.now(), status: 503, ttl: 0, body: JSON.stringify({ code: "NO_KEY", message: "서버에 지하철 인증키가 없어요" }) };
  const url = `http://swopenapi.seoul.go.kr/api/subway/${encodeURIComponent(key)}/json/realtimePosition/0/200/${encodeURIComponent(line)}`;
  const res = await fetch(url, { signal: AbortSignal.timeout(7000) });
  const root = await res.json() as Record<string, any>;
  const list = root.realtimePositionList;
  const code = String(root.code ?? root.errorMessage?.code ?? "");
  if (Array.isArray(list) || code === "INFO-200") {
    const rows = (Array.isArray(list) ? list : []).map((r: Record<string, unknown>) =>
      Object.fromEntries(SLIM.map((k) => [k, r[k] ?? ""]))
    );
    return { at: Date.now(), status: 200, ttl: SUBWAY_TTL, body: JSON.stringify({ realtimePositionList: rows, fetchedAt: new Date().toISOString() }) };
  }
  // 인증키·한도 오류는 앱이 이유를 보여 줄 수 있게 코드와 메시지만 넘긴다.
  const message = String(root.message ?? root.errorMessage?.message ?? "서울시 응답에 열차 정보가 없어요");
  return { at: Date.now(), status: 502, ttl: 0, body: JSON.stringify({ code, message }) };
}

async function loadTago(op: string, params: URLSearchParams): Promise<Entry> {
  let key = Deno.env.get("DATA_GO_KR_KEY") ?? "";
  if (!key) return { at: Date.now(), status: 503, ttl: 0, body: JSON.stringify({ code: "NO_KEY", message: "서버에 공공데이터포털 인증키가 없어요" }) };
  if (!key.includes("%")) key = encodeURIComponent(key);
  const ttl = TAGO_OPS[op].ttl;
  const query = TAGO_OPS[op].params.map((p) => `&${p}=${encodeURIComponent(params.get(p) ?? "")}`).join("");
  const url = `https://apis.data.go.kr/1613000/TrainInfo/${op}?serviceKey=${key}&_type=json&numOfRows=400&pageNo=1${query}`;
  const res = await fetch(url, { signal: AbortSignal.timeout(8000) });
  const text = await res.text();
  let ok = false;
  try {
    ok = Boolean((JSON.parse(text) as Record<string, any>)?.response?.body);
  } catch (_) {
    ok = false;
  }
  if (ok) return { at: Date.now(), status: 200, ttl, body: text };
  const reason = text.includes("SERVICE_KEY") ? "서버의 공공데이터포털 인증키가 등록되지 않았어요"
    : text.includes("LIMITED_NUMBER") ? "공공데이터포털 하루 호출 한도를 넘었어요" : "공공데이터포털 응답을 읽지 못했어요";
  // 원인을 알 수 있게 원본 응답 앞부분을 붙인다(인증키는 응답에 들어 있지 않다).
  const detail = `${res.status} ${text.replace(/\s+/g, " ").slice(0, 160)}`;
  return { at: Date.now(), status: 502, ttl: 0, body: JSON.stringify({ code: "TAGO", message: reason, detail }) };
}

/** 응답 어디에 있든 빠른하차 항목(qckgffVhclDoorNo가 있는 객체)을 모은다. */
function exitItems(node: unknown, out: Record<string, unknown>[] = []): Record<string, unknown>[] {
  if (Array.isArray(node)) node.forEach((n) => exitItems(n, out));
  else if (node && typeof node === "object") {
    const o = node as Record<string, unknown>;
    if ("qckgffVhclDoorNo" in o) out.push(o);
    else Object.values(o).forEach((v) => exitItems(v, out));
  }
  return out;
}

const str = (v: unknown) => (v == null ? "" : String(v)).trim();

async function loadExitOnce(key: string, name: string): Promise<{ ok: boolean; items: Record<string, string>[]; raw: string; status: number }> {
  const url = `https://apis.data.go.kr/B553766/inout/getFstExit?serviceKey=${key}&pageNo=1&numOfRows=1000&dataType=JSON&stnNm=${encodeURIComponent(name)}`;
  const res = await fetch(url, { signal: AbortSignal.timeout(8000) });
  const raw = await res.text();
  let root: unknown;
  try {
    root = JSON.parse(raw);
  } catch (_) {
    return { ok: false, items: [], raw, status: res.status };
  }
  const items = exitItems(root).map((r) => ({
    line: str(r.lineNm),
    station: str(r.stnNm),
    dir: str(r.upbdnbSe),
    toward: str(r.drtnInfo),
    door: str(r.qckgffVhclDoorNo),
    facility: str(r.plfmCmgFac),
    place: str(r.facPstnNm),
    floor: str(r.fwkPstnNm),
  })).filter((r) => r.door);
  return { ok: res.status === 200, items, raw, status: res.status };
}

async function loadExit(station: string): Promise<Entry> {
  let key = Deno.env.get("DATA_GO_KR_KEY") ?? "";
  if (!key) return { at: Date.now(), status: 503, ttl: 0, body: JSON.stringify({ code: "NO_KEY", message: "서버에 공공데이터포털 인증키가 없어요" }) };
  if (!key.includes("%")) key = encodeURIComponent(key);
  // 역 이름이 "강남" 또는 "강남역"으로 들어 있을 수 있어 둘 다 해 본다.
  let result = await loadExitOnce(key, station);
  if (result.ok && result.items.length === 0 && !station.endsWith("역")) {
    const again = await loadExitOnce(key, `${station}역`);
    if (again.ok) result = again;
  }
  if (result.ok) {
    return { at: Date.now(), status: 200, ttl: EXIT_TTL, body: JSON.stringify({ station, items: result.items }) };
  }
  const reason = result.raw.includes("SERVICE_KEY") || result.raw.includes("Unauthorized") ? "빠른하차 API 사용 승인이 아직 안 됐어요"
    : result.raw.includes("LIMITED") ? "공공데이터포털 하루 호출 한도를 넘었어요" : "빠른하차 응답을 읽지 못했어요";
  const detail = `${result.status} ${result.raw.replace(/\s+/g, " ").slice(0, 160)}`;
  return { at: Date.now(), status: 502, ttl: 0, body: JSON.stringify({ code: "EXIT", message: reason, detail }) };
}

async function loadBusanTime(scode: string, day: string, updown: string): Promise<Entry> {
  let key = Deno.env.get("DATA_GO_KR_KEY") ?? "";
  if (!key) return { at: Date.now(), status: 503, ttl: 0, body: JSON.stringify({ code: "NO_KEY", message: "서버에 공공데이터포털 인증키가 없어요" }) };
  if (!key.includes("%")) key = encodeURIComponent(key);
  const url = `https://apis.data.go.kr/B551542/trainTime/getTrainTime?serviceKey=${key}&pageNo=1&numOfRows=3000` +
    `&day=${day}&updown=${updown}&stime=0000&etime=2400&act=json&scode=${scode}`;
  const res = await fetch(url, { signal: AbortSignal.timeout(10000) });
  const text = await res.text();
  let ok = false;
  try {
    const root = JSON.parse(text);
    ok = res.status === 200 && root != null && typeof root === "object";
  } catch (_) {
    ok = false;
  }
  if (ok) return { at: Date.now(), status: 200, ttl: TIMETABLE_TTL, body: text };
  const reason = text.includes("SERVICE_KEY") || text.includes("Unauthorized") ? "부산 시각표 API 사용 승인이 아직 안 됐어요"
    : text.includes("LIMITED") ? "공공데이터포털 하루 호출 한도를 넘었어요" : "부산 시각표 응답을 읽지 못했어요";
  const detail = `${res.status} ${text.replace(/\s+/g, " ").slice(0, 200)}`;
  return { at: Date.now(), status: 502, ttl: 0, body: JSON.stringify({ code: "BUSAN", message: reason, detail }) };
}

Deno.serve(async (req) => {
  if (req.method !== "GET") return new Response("method not allowed", { status: 405 });
  const url = new URL(req.url);
  const path = url.pathname.split("/").filter(Boolean).pop() ?? "";

  if (path === "health") {
    return json({ ok: true, subwayKey: Boolean(Deno.env.get("SEOUL_SUBWAY_API_KEY")), railKey: Boolean(Deno.env.get("DATA_GO_KR_KEY")), cached: cache.size });
  }

  if (path === "subway") {
    const line = url.searchParams.get("line") ?? "";
    if (!LINES.has(line)) return json({ code: "BAD_LINE", message: "지원하지 않는 노선이에요" }, 400);
    const entry = await cached(`subway:${line}`, SUBWAY_TTL, () => loadSubway(line));
    return json(entry.body, entry.status, entry.status === 200 ? 10 : 0);
  }

  if (path === "tago") {
    const op = url.searchParams.get("op") ?? "";
    const spec = TAGO_OPS[op];
    if (!spec) return json({ code: "BAD_OP", message: "지원하지 않는 요청이에요" }, 400);
    for (const p of spec.params) {
      if (!/^[A-Za-z0-9]{1,20}$/.test(url.searchParams.get(p) ?? "")) return json({ code: "BAD_PARAM", message: `${p} 값이 올바르지 않아요` }, 400);
    }
    const key = `tago:${op}:${spec.params.map((p) => url.searchParams.get(p)).join(",")}`;
    const entry = await cached(key, spec.ttl, () => loadTago(op, url.searchParams));
    return json(entry.body, entry.status, entry.status === 200 ? 600 : 0);
  }

  if (path === "busantime") {
    const scode = url.searchParams.get("scode") ?? "";
    const day = url.searchParams.get("day") ?? "1";
    const updown = url.searchParams.get("updown") ?? "0";
    if (!/^\d{2,3}$/.test(scode) || !/^[0-9]$/.test(day) || !/^[0-9]$/.test(updown)) {
      return json({ code: "BAD_PARAM", message: "역 번호·요일·방향이 올바르지 않아요" }, 400);
    }
    const entry = await cached(`busan:${scode}:${day}:${updown}`, TIMETABLE_TTL, () => loadBusanTime(scode, day, updown));
    return json(entry.body, entry.status, entry.status === 200 ? 3600 : 0);
  }

  if (path === "exit") {
    const station = (url.searchParams.get("station") ?? "").trim();
    if (!/^[가-힣A-Za-z0-9·()\- ]{1,20}$/.test(station)) return json({ code: "BAD_PARAM", message: "역 이름이 올바르지 않아요" }, 400);
    const entry = await cached(`exit:${station}`, EXIT_TTL, () => loadExit(station));
    return json(entry.body, entry.status, entry.status === 200 ? 86400 : 0);
  }

  return json({ code: "NOT_FOUND", message: "없는 주소예요" }, 404);
});
