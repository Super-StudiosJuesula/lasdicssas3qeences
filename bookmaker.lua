-- AI Book Maker v1.1 - Creador e Impresor de Libros (Con config.lua)

-- Comprobar si existe el archivo de configuracion
if not fs.exists("config.lua") then
    print("ERROR: No se encontro el archivo 'config.lua'.")
    print("Por favor, crea el archivo con tu API Key antes de continuar.")
    return
end

-- Cargar la configuracion
local config = dofile("config.lua")
local GROQ_API_KEY = config.GROQ_API_KEY
local GROQ_MODEL = config.GROQ_MODEL or "llama-3.1-8b-instant"

if not GROQ_API_KEY or GROQ_API_KEY == "" then
    print("ERROR: La API Key no esta definida en config.lua")
    return
end

-- Buscar Impresora
local printer = peripheral.find("printer")

-- ===== Funciones Auxiliares =====
local function parseJSONMaybe(s)
  if type(s) ~= "string" then return nil end
  local jsonBlock = s:match("```[jJ]son\n?(.-)```") or s:match("```\n?(.-)```")
  if jsonBlock then
    local ok, obj = pcall(textutils.unserializeJSON, jsonBlock)
    if ok and type(obj) == "table" then return obj end
  end
  local ok, obj = pcall(textutils.unserializeJSON, s)
  if ok and type(obj) == "table" then return obj end
  local start_idx = string.find(s, "{")
  local end_idx = string.find(string.reverse(s), "}")
  if start_idx and end_idx then
    local cleanStr = string.sub(s, start_idx, #s - end_idx + 1)
    local ok2, obj2 = pcall(textutils.unserializeJSON, cleanStr)
    if ok2 and type(obj2) == "table" then return obj2 end
  end
  return nil
end

local function wrapLines(text, width)
  local lines = {}
  for paragraph in string.gmatch(text, "([^\n]+)") do
    local line = ""
    for word in string.gmatch(paragraph, "%S+") do
      if #line + #word + 1 > width then 
        if #line > 0 then table.insert(lines, line) end
        line = word
      else 
        if #line > 0 then line = line .. " " .. word else line = word end 
      end
    end
    if #line > 0 then table.insert(lines, line) end
  end
  return lines
end

-- ===== Groq (Core HTTP) =====
local function doGroqRequest(messages)
  if not http then return nil, "HTTP no esta habilitado en la config del server." end
  local url = "https://api.groq.com/openai/v1/chat/completions"
  local body = textutils.serializeJSON({ model = GROQ_MODEL, temperature = 0.6, messages = messages }) 
  local headers = { ["Content-Type"] = "application/json", ["Authorization"] = "Bearer " .. GROQ_API_KEY }
  local resp, err = http.post(url, body, headers)
  if not resp then return nil, "Fallo de conexion HTTP con Groq" end
  local raw = resp.readAll(); resp.close()
  local ok, data = pcall(textutils.unserializeJSON, raw)
  if not ok or not data.choices then return nil, "Error decodificando JSON de Groq" end
  return data.choices[1].message.content, nil
end

local function generateBookWithAI(bookType, pagesCount, plot)
  local sysPrompt = "Eres un escritor experto y conciso. NO uses tildes ni la letra eñe (usa 'n'). Tu unico trabajo es generar un libro y devolverlo ESTRICTAMENTE en formato JSON. Formato requerido: {\"titulo\": \"Titulo inventado\", \"paginas\": [\"texto de pag 1\", \"texto de pag 2\"]}. IMPORTANTE: El array 'paginas' debe tener EXACTAMENTE la cantidad de paginas solicitadas. Cada pagina no debe superar los 250 caracteres para que encaje fisicamente en la impresora."
  
  local userPrompt = "Crea un libro de tipo/genero: '" .. bookType .. "'.\n"
  userPrompt = userPrompt .. "Debe tener EXACTAMENTE " .. pagesCount .. " paginas.\n"
  if plot and plot ~= "" then
    userPrompt = userPrompt .. "Trama o tema central: " .. plot
  else
    userPrompt = userPrompt .. "Trama: Inventate una trama interesante basandote en el genero."
  end

  print("\n[AI] Conectando con Groq y escribiendo el libro... (Por favor espera)")
  local content, err = doGroqRequest({ 
    {role="system", content=sysPrompt}, 
    {role="user", content=userPrompt} 
  })

  if not content then return nil, err end
  local bookObj = parseJSONMaybe(content)
  if not bookObj or not bookObj.titulo or not bookObj.paginas then
    return nil, "La IA no devolvio un formato de libro valido."
  end
  
  return bookObj, nil
end

-- ===== Logica de Impresora =====
local function printBook(bookObj)
  if not printer then return false, "No se encontro ninguna impresora conectada." end
  if printer.getPaperLevel() == 0 then return false, "La impresora no tiene papel." end
  if printer.getInkLevel() == 0 then return false, "La impresora no tiene tinta." end

  print("\n[Impresora] Iniciando impresion del libro: " .. bookObj.titulo)
  
  local w, h = printer.getPageSize()
  
  for i, pageText in ipairs(bookObj.paginas) do
    if not printer.newPage() then
      return false, "Error al iniciar pagina " .. i .. " (¿Te quedaste sin papel/tinta a medias?)"
    end
    
    printer.setPageTitle(string.sub(bookObj.titulo, 1, 16))
    
    local lines = wrapLines(pageText, w)
    for lineNum, lineObj in ipairs(lines) do
      if lineNum <= h then
        printer.setCursorPos(1, lineNum)
        printer.write(lineObj)
      end
    end
    
    printer.endPage()
    print(" -> Pagina " .. i .. " impresa correctamente.")
  end
  
  return true, "¡Libro impreso con exito! Recogelo de la bandeja de salida."
end

-- ===== Interfaz de Usuario =====
local function uiLoop()
  while true do
    term.clear(); term.setCursorPos(1,1)
    print("====================================")
    print("       AI BOOK MAKER v1.1")
    print("====================================")
    
    if not printer then
      print("[!] ADVERTENCIA: No se detecta Impresora.")
    else
      print("[OK] Impresora detectada.")
      print(" -> Papel: " .. printer.getPaperLevel() .. " | Tinta: " .. printer.getInkLevel())
    end
    print("------------------------------------")
    print("1) Crear e Imprimir un Libro")
    print("Q) Salir")
    
    local opt = string.lower(read())
    
    if opt == "1" then
      if not printer then
         print("\nERROR: Conecta una impresora primero.")
         sleep(2)
      else
         print("\n--- NUEVO LIBRO ---")
         print("¿Que genero/tipo de libro? (Ej: Fantasia, Manual, Poesia):")
         local bType = read()
         
         print("¿Cuantas paginas? (Recomendado 2 a 5):")
         local pCount = tonumber(read()) or 3
         
         print("Trama o tema (Opcional, presiona ENTER para omitir):")
         local bPlot = read()
         
         local book, err = generateBookWithAI(bType, pCount, bPlot)
         
         if not book then
           print("\n[X] Error: " .. tostring(err))
         else
           local success, msg = printBook(book)
           if success then
             print("\n[V] " .. msg)
           else
             print("\n[X] Error de impresion: " .. msg)
           end
         end
         print("\nPresiona ENTER para continuar...")
         read()
      end
    elseif opt == "q" then
      term.clear(); term.setCursorPos(1,1)
      print("Saliendo del Creador de Libros...")
      return
    end
  end
end

-- Iniciar App
uiLoop()
