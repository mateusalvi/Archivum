local ADDON, ns = ...

-- The addon's own words in the client's language. ns.T("English text")
-- returns the translation, or the text itself when there is none (so a
-- missing line just stays English). Names of items, quests, NPCs and zones
-- come from the data and are translated there, not here.
--
-- Translated through the shared widgets: tab names, buttons, check boxes,
-- search boxes, sort and filter buttons, section titles and page tabs, and
-- the few messages listed below. The text inside page rows stays English.

local L = {}
ns.L = L

local loc = GetLocale and GetLocale() or "enUS"
if loc == "ptPT" then loc = "ptBR" end

function ns.T(s)
  if type(s) ~= "string" then return s end
  return L[s] or s
end

if loc ~= "ptBR" then return end

-- Portuguese (Brazil).
local T = {
  -- Tabs
  ["Items"] = "Itens", ["Quests"] = "Missões", ["NPCs"] = "PNJs", ["Professions"] = "Profissões",
  ["Dungeons"] = "Masmorras", ["Inspector"] = "Inspetor", ["Options"] = "Opções",
  -- Buttons
  ["Link in Chat"] = "Linkar no chat", ["Show on Map"] = "Mostrar no mapa", ["Waypoint"] = "Marcador",
  ["Filters"] = "Filtros", ["Reset"] = "Redefinir", ["Clear"] = "Limpar", ["Default"] = "Padrão",
  ["Transmog"] = "Transmogrificação", ["Dressing Room"] = "Provador", ["Waypoint to Entrance"] = "Marcador na entrada",
  ["Entrance on Map"] = "Entrada no mapa", ["Unfold everything"] = "Desdobrar tudo",
  ["Reset size and position"] = "Redefinir tamanho e posição", ["Change shortcut"] = "Mudar atalho",
  ["Set key"] = "Definir tecla",
  -- Check boxes
  ["Hide completed quests"] = "Ocultar missões concluídas", ["Near my level"] = "Perto do meu nível",
  ["Skill-ups for me only"] = "Só o que me dá pontos", ["Usable by my class"] = "Usável pela minha classe",
  ["Uncollected appearances"] = "Aparências não coletadas", ["My level only"] = "Só o meu nível",
  ["Lock window position"] = "Travar posição da janela", ["Close with Escape"] = "Fechar com Esc",
  ["Show the minimap button"] = "Mostrar o botão no minimapa",
  ["Show item tooltips when hovering lists"] = "Mostrar dicas de itens ao passar o mouse nas listas",
  ["Show the 3D preview beside the window"] = "Mostrar a prévia 3D ao lado da janela",
  ["Use the Questie database when it is installed"] = "Usar o banco de dados do Questie quando instalado",
  ["Names in my language (ForeverDB_Locales, after /reload)"] = "Nomes no meu idioma (ForeverDB_Locales, após /reload)",
  -- Search boxes
  ["Search items"] = "Buscar itens", ["Search quests"] = "Buscar missões", ["Search NPCs"] = "Buscar PNJs",
  ["Search dungeons"] = "Buscar masmorras",
  ["Search everything"] = "Buscar em tudo",
  ["Preparing search..."] = "Preparando a busca...", ["Nothing found"] = "Nada encontrado",
  ["See all %d matches in the Inspector"] = "Ver todos os %d resultados no Inspetor",
  -- Sort and filter buttons
  ["Sort: Level"] = "Ordem: nível", ["Sort: Name"] = "Ordem: nome", ["Sort: Item level"] = "Ordem: nível do item",
  ["Sort: Rarity"] = "Ordem: raridade",
  ["Sort: Armor"] = "Ordem: armadura", ["Sort: Strength"] = "Ordem: força", ["Sort: Agility"] = "Ordem: agilidade",
  ["Sort: Stamina"] = "Ordem: vigor", ["Sort: Intellect"] = "Ordem: intelecto", ["Sort: Spirit"] = "Ordem: espírito",
  ["Sort: DPS"] = "Ordem: DPS", ["Sort: Sell price"] = "Ordem: preço de venda", ["All ranks"] = "Todas as categorias", ["Elites"] = "Elites",
  ["Rares"] = "Raros", ["Bosses"] = "Chefes", ["All"] = "Todas", ["Completed"] = "Concluídas",
  ["Not completed"] = "Não concluídas", ["Show"] = "Mostrar",
  -- Options headers and notes
  ["Window"] = "Janela", ["Display"] = "Exibição", ["Data"] = "Dados", ["Inspect shortcut"] = "Atalho de inspeção",
  ["Open window key"] = "Tecla para abrir a janela", ["Text size"] = "Tamanho do texto", ["Scale"] = "Escala",
  ["Page brightness"] = "Brilho das páginas",
  ["Dims the book's pages (70% by default; 100% is full brightness). Right-click to reset."] =
    "Escurece as páginas do livro (70% por padrão; 100% é o brilho original). Clique direito para redefinir.",
  ["Locked while Simple UI is enabled."] = "Bloqueado enquanto a interface simples estiver ativada.",
  ["Locked until Enable Simple UI is checked."] = "Bloqueado até ativar a interface simples.",
  ["Background opacity"] = "Opacidade do fundo",
  ["Adjusts the Simple UI background opacity (95% by default). Right-click to reset."] =
    "Ajusta a opacidade do fundo da interface simples (95% por padrão). Clique direito para redefinir.",
  ["Forgets which list groups and page sections you opened or folded."] =
    "Esquece quais grupos e seções você abriu ou dobrou.",
  -- Page tabs
  ["Overview"] = "Visão geral", ["Sources"] = "Origens", ["Start & Finish"] = "Início e entrega", ["Chain"] = "Sequência",
  ["Rewards"] = "Recompensas", ["Drops"] = "Saques", ["Sells"] = "Vende", ["Contains"] = "Contém", ["Objects"] = "Objetos",
  ["Criteria"] = "Critérios", ["Used in"] = "Usado em", ["Sells & teaches"] = "Vende e ensina",
  ["See all"] = "Ver tudo",
  -- Section titles
  ["DETAILS"] = "DETALHES", ["STARTS QUEST"] = "INICIA MISSÃO", ["DROPPED BY"] = "SAQUEADO DE",
  ["WHERE TO FARM"] = "ONDE FARMAR", ["FOUND IN"] = "ENCONTRADO EM", ["INSIDE CONTAINERS"] = "DENTRO DE RECIPIENTES",
  ["REWARD FROM"] = "RECOMPENSA DE", ["SOLD BY"] = "VENDIDO POR", ["USED IN QUESTS"] = "USADO EM MISSÕES",
  ["PART OF A SET"] = "PARTE DE UM CONJUNTO", ["REAGENTS"] = "REAGENTES",
  ["DESCRIPTION"] = "DESCRIÇÃO", ["OBJECTIVES"] = "OBJETIVOS", ["ON COMPLETION"] = "AO CONCLUIR",
  ["QUEST GIVER"] = "QUEM DÁ A MISSÃO", ["STARTS FROM OBJECT"] = "COMEÇA EM OBJETO", ["STARTS FROM ITEM"] = "COMEÇA EM ITEM",
  ["TURN IN"] = "ENTREGA", ["TURN IN AT OBJECT"] = "ENTREGA EM OBJETO", ["KILL / TALK TO"] = "MATAR / FALAR COM",
  ["COLLECT"] = "COLETAR", ["USE OBJECT"] = "USAR OBJETO", ["CHAIN"] = "SEQUÊNCIA",
  ["REWARD: XP AND MONEY"] = "RECOMPENSA: XP E DINHEIRO", ["REWARD: YOU RECEIVE"] = "RECOMPENSA: VOCÊ RECEBE",
  ["REWARD: CHOOSE ONE"] = "RECOMPENSA: ESCOLHA UMA", ["REWARDS"] = "RECOMPENSAS", ["STARTS QUESTS"] = "INICIA MISSÕES",
  ["ENDS QUESTS"] = "CONCLUI MISSÕES", ["DROPS"] = "SAQUES", ["SELLS"] = "VENDE", ["CONTAINS"] = "CONTÉM",
  ["DUNGEON ENTRANCES"] = "ENTRADAS DE MASMORRAS", ["QUESTS"] = "MISSÕES", ["QUEST GIVERS"] = "QUEM DÁ MISSÕES",
  ["VENDORS"] = "VENDEDORES", ["PROFESSION TRAINERS"] = "INSTRUTORES DE PROFISSÃO", ["RARES AND BOSSES"] = "RAROS E CHEFES",
  ["GATHERING AND CHESTS"] = "COLETA E BAÚS", ["QUEST OBJECTS"] = "OBJETOS DE MISSÃO", ["PIECES"] = "PEÇAS",
  ["WHERE THE PIECES COME FROM"] = "DE ONDE VÊM AS PEÇAS", ["BOSSES"] = "CHEFES", ["TAUGHT BY"] = "ENSINADO POR",
  -- Dungeon journal
  ["All loot"] = "Todo o saque", ["Usable by me"] = "Usável por mim", ["New in Forever"] = "Novas no Forever",
  ["Other loot"] = "Outros saques", ["NPC page"] = "Página do PNJ", ["Raid"] = "Raide", ["Dungeon"] = "Masmorra",
  ["Raids"] = "Raides", ["Rare"] = "Raro", ["Other"] = "Outros", ["Select a dungeon or raid"] = "Selecione uma masmorra ou raide",
  ["ABOUT"] = "SOBRE", ["YOUR PROGRESS"] = "SEU PROGRESSO",
  ["New"] = "Nova", ["Killed"] = "Derrotado", ["Loot"] = "Saque", ["dungeons"] = "masmorras", ["raids"] = "raides",
  ["Nothing matches"] = "Nada encontrado",
  ["Use AtlasLoot Forever for dungeon bosses and loot"] = "Usar o AtlasLoot Forever para chefes e saques das masmorras",
  ["Pause background work in combat"] = "Pausar tarefas em segundo plano em combate",
  ["Data status"] = "Estado dos dados",
  ["Not set"] = "Não definida",
  ["or"] = "ou",
  ["Questie database connected"] = "Banco de dados do Questie conectado",
  ["Questie database not detected"] = "Banco de dados do Questie não detectado",
  ["Adds quest objectives, quests started by items and objects, breadcrumbs, reputation "
    .. "rewards, NPC services and more sources. Everything else works without it."] =
    "Adiciona objetivos de missões, missões iniciadas por itens e objetos, sequências, "
    .. "recompensas de reputação, serviços de PNJs e mais fontes. Todo o resto funciona sem ele.",
  ["all groups and sections are back to their starting fold."] =
    "todos os grupos e seções voltaram ao estado inicial.",
  -- Inspector
  ["BROWSE"] = "EXPLORAR", ["TYPE 2 OR MORE LETTERS"] = "DIGITE 2 OU MAIS LETRAS", ["Zones"] = "Zonas",
  ["Factions"] = "Facções", ["Item sets"] = "Conjuntos", ["Recently inspected"] = "Inspecionados recentemente",
  ["Nothing inspected yet"] = "Nada inspecionado ainda", ["Loading..."] = "Carregando...",
  ["Clear history"] = "Limpar histórico",
  ["Item Sets"] = "Conjuntos", ["Cities"] = "Capitais", ["Pinned"] = "Fixados", ["Pin"] = "Fixar", ["Unpin"] = "Desafixar",
  ["Search zones"] = "Buscar zonas", ["Search factions"] = "Buscar facções", ["Search item sets"] = "Buscar conjuntos",
  ["Select a zone"] = "Selecione uma zona", ["Select a faction"] = "Selecione uma facção",
  ["Select an item set"] = "Selecione um conjunto", ["Alliance"] = "Aliança", ["Horde"] = "Horda",
  ["Alliance Forces"] = "Forças da Aliança", ["Horde Forces"] = "Forças da Horda",
  ["Steamwheedle Cartel"] = "Cartel Bondebico", ["You"] = "Você", ["quests give reputation"] = "missões dão reputação",
  ["pieces"] = "peças", ["open in Archivum"] = "abrir no Archivum",
  ["Hint on game tooltips"] = "Dica nas tooltips do jogo",
  ["Favorites"] = "Favoritos", ["Add to favorites"] = "Adicionar aos favoritos",
  ["Remove from favorites"] = "Remover dos favoritos", ["Cosmetic"] = "Cosmético", ["Weapons"] = "Armas",
  ["wings"] = "alas",["Click to fold"] = "Clique para recolher", ["Click to show its wings"] = "Clique para mostrar as alas",
  -- Kinds
  ["Item"] = "Item", ["Quest"] = "Missão", ["NPC"] = "PNJ", ["Object"] = "Objeto", ["Zone"] = "Zona",
  ["Faction"] = "Facção", ["Item set"] = "Conjunto",
  -- Messages and empty states
  ["No data loaded. See the Options tab."] = "Nenhum dado carregado. Veja a aba Opções.",
  ["No map positions"] = "Sem posições no mapa", ["spots"] = "locais", ["spot"] = "local", ["Done"] = "Feita",
  -- 0.12 / 0.13: entry header, footer, cross-links, reputation
  ["CRAFTED WITH"] = "FEITO COM", ["REAGENT IN RECIPES"] = "REAGENTE EM RECEITAS", ["CREATES"] = "CRIA",
  ["LEARNED FROM ITEM"] = "APRENDIDA PELO ITEM", ["%s RECIPES FROM TRAINERS"] = "RECEITAS DE %s DOS INSTRUTORES",
  ["REPUTATION REWARDS"] = "RECOMPENSAS DE REPUTAÇÃO", ["QUARTERMASTERS"] = "INTENDENTES",
  ["QUARTERMASTER"] = "INTENDENTE", ["REPUTATION"] = "REPUTAÇÃO", ["VENDOR ITEMS"] = "ITENS DE VENDEDORES",
  ["requires"] = "exige", ["reputation rewards"] = "recompensas de reputação", ["quartermasters"] = "intendentes",
  ["Reading vendor items for reputation rewards: %d of %d"] = "Lendo itens de vendedores atrás de recompensas: %d de %d",
  ["item level"] = "nível de item", ["sells for"] = "vende por", ["can't be sold"] = "não pode ser vendido",
  ["Drag to scale the book"] = "Arraste para redimensionar o livro",
  ["It keeps its shape; Options > Reset size and position restores it."] =
    "Ele mantém a proporção; Opções > Redefinir tamanho e posição o restaura.",
  ["Map"] = "Mapa", ["Recipe spell"] = "Feitiço de receita", ["Levels"] = "Níveis",
  ["Back"] = "Voltar", ["Forward"] = "Avançar",
  ["Steps through the entries you opened, on any tab, each on its own tab again."] =
    "Percorre o que você abriu, em qualquer aba, cada um na sua própria aba.",
  -- Quest states
  ["In your quest log"] = "No seu registro de missões", ["Needs the quest before it"] = "Precisa da missão anterior",
  ["Available"] = "Disponível", ["Above your level"] = "Acima do seu nível", ["Active"] = "Ativa",
  ["Locked"] = "Bloqueada", ["High"] = "Alta",
  -- Empty lists and pages
  ["Nothing matches \"%s\"."] = "Nada corresponde a \"%s\".",
  ["Try fewer letters, or Search everything in the Inspector."] =
    "Tente menos letras, ou a Busca geral no Inspetor.",
  ["Nothing to show yet."] = "Nada para mostrar ainda.",
  ["Nothing passes the filters. Open Filters and clear some."] = "Nada passa nos filtros. Abra Filtros e limpe alguns.",
  ["Nothing to show: \"Hide completed quests\" or \"Near my level\" may be hiding every quest."] =
    "Nada para mostrar: \"Ocultar missões concluídas\" ou \"Perto do meu nível\" podem estar ocultando todas.",
  ["Nothing to show: \"Skill-ups for me only\" hides recipes that no longer raise your skill."] =
    "Nada para mostrar: \"Só o que me dá pontos\" oculta receitas que não sobem mais sua perícia.",
  ["Nothing else is known about this entry. The other pages may have more."] =
    "Nada mais se sabe sobre isto. As outras páginas podem ter mais.",
  ["Nothing known for this page."] = "Nada conhecido para esta página.",
  ["Nothing is known about this entry yet."] = "Ainda não se sabe nada sobre isto.",
  -- 0.14: Classes and Trainers tabs
  ["Classes"] = "Classes", ["Trainers"] = "Instrutores", ["Search abilities"] = "Buscar habilidades",
  ["Select an ability or a trainer"] = "Selecione uma habilidade ou um instrutor", ["My class only"] = "Só a minha classe",
  ["ranks"] = "graus", ["level"] = "nível", ["up to level"] = "até o nível", ["abilities"] = "habilidades",
  ["Rank"] = "Grau", ["Known"] = "Conhecida", ["No trainers known"] = "Nenhum instrutor conhecido",
  ["RANKS"] = "GRAUS", ["TRAINERS"] = "INSTRUTORES", ["You can learn it"] = "Você pode aprender",
  ["From level"] = "A partir do nível", ["Spell"] = "Feitiço", ["%s ABILITIES"] = "HABILIDADES DE %s",
  ["Search trainers"] = "Buscar instrutores", ["Select a trainer"] = "Selecione um instrutor",
  ["Class trainers"] = "Instrutores de classe", ["Profession trainers"] = "Instrutores de profissão",
  ["Weapon masters"] = "Mestres de armas", ["trainers"] = "instrutores",
  ["Arms"] = "Armas", ["Fury"] = "Fúria", ["Protection"] = "Proteção", ["Holy"] = "Sagrado",
  ["Retribution"] = "Retribuição", ["Beast Mastery"] = "Domínio de Feras", ["Marksmanship"] = "Precisão",
  ["Survival"] = "Sobrevivência", ["Assassination"] = "Assassinato", ["Combat"] = "Combate",
  ["Subtlety"] = "Subterfúgio", ["Discipline"] = "Disciplina", ["Shadow"] = "Sombra", ["Elemental"] = "Elemental",
  ["Enhancement"] = "Aperfeiçoamento", ["Restoration"] = "Restauração", ["Arcane"] = "Arcano", ["Fire"] = "Fogo",
  ["Frost"] = "Gelo", ["Affliction"] = "Suplício", ["Demonology"] = "Demonologia", ["Destruction"] = "Destruição",
  ["Balance"] = "Equilíbrio", ["Feral Combat"] = "Combate Feral",
  ["Swords"] = "Espadas", ["Axes"] = "Machados", ["Bows"] = "Arcos", ["Guns"] = "Armas de fogo", ["Maces"] = "Maças",
  ["Two-Handed Swords"] = "Espadas de duas mãos", ["Staves"] = "Báculos", ["Two-Handed Maces"] = "Maças de duas mãos",
  ["Unarmed"] = "Desarmado", ["Two-Handed Axes"] = "Machados de duas mãos", ["Daggers"] = "Adagas",
  ["Thrown"] = "Arremesso", ["Crossbows"] = "Bestas", ["Wands"] = "Varinhas", ["Polearms"] = "Armas de haste",
  ["Fist Weapons"] = "Armas de punho", ["other races"] = "outras raças",
  -- 0.16: first-open warm-up
  ["Preparing Archivum:"] = "Preparando o Archivum:", ["Loading the cache"] = "Carregando o cache",
  ["Indexing sources"] = "Indexando fontes", ["Indexing quests"] = "Indexando missões",
  ["Indexing items"] = "Indexando itens", ["Indexing NPCs"] = "Indexando PNJs",
  ["Indexing search"] = "Indexando a busca", ["Reading dungeons"] = "Lendo masmorras",
  ["Indexing recipes"] = "Indexando receitas", ["Faction rewards"] = "Recompensas de facção",
  ["Nothing in this group. A search or a filter may be hiding its entries."] =
    "Nada neste grupo. Uma busca ou um filtro pode estar ocultando o que há nele.",
  -- 0.15.1: item sets from the game, item spells, shared appearances
  ["Cloth"] = "Tecido", ["Leather"] = "Couro", ["Mail"] = "Malha", ["Plate"] = "Placas",
  ["SET BONUSES"] = "BÔNUS DO CONJUNTO", ["SAME APPEARANCE"] = "MESMA APARÊNCIA", ["ITEM SPELL"] = "FEITIÇO DO ITEM",
  ["Loading the set bonuses..."] = "Carregando os bônus do conjunto...", ["collected"] = "coletada", ["not collected"] = "não coletada",
  -- 0.15.2: Needed for
  ["Needed for"] = "Necessário para", ["NEEDED FOR QUESTS"] = "NECESSÁRIO PARA MISSÕES",
  ["needed to take or hand in"] = "necessário para pegar ou entregar",
  -- 0.16: Overview map, New in Forever
  ["%d more zones"] = "mais %d zonas",
  ["Click the map for the full window"] = "Clique no mapa para a janela inteira",
  ["Show on map"] = "Mostrar no mapa",
  ["Click to open the Archivum map, with every zone and the role of each spot."] =
    "Clique para abrir o mapa do Archivum, com todas as zonas e o papel de cada local.",
  ["No map art for this zone on this client."] = "Sem arte de mapa para esta zona neste cliente.",
  ["New in WoW Forever"] = "Novo no WoW Forever", ["data pending"] = "dados pendentes",
  -- 0.16.3: zone fishing & bind filter
  ["FISHING"] = "PESCA", ["BIND"] = "VÍNCULO",
  ["BoE"] = "BoE", ["BoP"] = "BoP",
  ["Filter by bind type (BoE, BoP, Quest)."] = "Filtrar por tipo de vínculo (BoE, BoP, Missão).",
  ["Appearance"] = "Aparência", ["Window & Navigation"] = "Janela e navegação",
  ["Shortcuts"] = "Atalhos", ["Gameplay & Lists"] = "Jogabilidade e listas",
  ["Integrations & Data"] = "Integrações e dados",
  ["Dims the book's pages (60% by default; 100% is full brightness). Right-click to reset."] =
    "Escurece as páginas do livro (60% por padrão; 100% é brilho máximo). Clique com o botão direito para redefinir.",
  ["Toy"] = "Brinquedo", ["Buy price:"] = "Preço de compra:", ["Limit: %d"] = "Limite: %d",
  ["Weekly quest"] = "Missão semanal", ["Removed from the game"] = "Removida do jogo",
  ["Replaced by: "] = "Substituída por: ",
  ["Type:"] = "Tipo:", ["Event:"] = "Evento:", ["TEACHES"] = "ENSINA",
  ["Requires Lockpicking %d"] = "Requer Arrombamento %d",
  ["Side:"] = "Lado:", ["Neutral"] = "Neutro",
  ["REPUTATION ITEMS"] = "ITENS DE REPUTAÇÃO", ["REPUTATION FROM KILLS"] = "REPUTAÇÃO POR ABATES",
  ["DISENCHANTS INTO"] = "DESENCANTA EM",
  -- Milestones 1-4: chains, abilities, talents, collections, map polish
  ["In log"] = "No registro", ["Current"] = "Atual",
  ["ABILITIES"] = "HABILIDADES", ["Abilities"] = "Habilidades", ["Focus:"] = "Foco:",
  ["Talents"] = "Talentos", ["Talent"] = "Talento", ["Tier"] = "Grau", ["Column"] = "Coluna",
  ["Tree:"] = "Árvore:", ["Ranks:"] = "Graus:", ["rank"] = "grau",
  ["COMPANION"] = "MASCOTE", ["Species:"] = "Espécie:", ["Creature:"] = "Criatura:",
  ["Collected"] = "Coletado", ["Not collected"] = "Não coletado", ["Collected:"] = "Coletados:",
  ["Dragonkin"] = "Draconiano", ["Flying"] = "Voador", ["Undead"] = "Morto-vivo",
  ["Critter"] = "Bicho", ["Magic"] = "Mágico", ["Beast"] = "Fera",
  ["Aquatic"] = "Aquático", ["Mechanical"] = "Mecânico",
  ["Uncollected mounts, pets & toys"] = "Montarias, mascotes e brinquedos não coletados",
  ["Drops it"] = "Saques", ["Found inside"] = "Encontrado dentro", ["Sells it"] = "Vende",
  ["Starts the quest"] = "Inicia a missão", ["Ends the quest"] = "Conclui a missão",
  ["Starts and ends the quest"] = "Inicia e conclui a missão", ["Quest objective"] = "Objetivo de missão",
  ["You (arrow)"] = "Você (seta)", ["Click to inspect"] = "Clique para inspecionar",
  ["Hover a spot for what it is  ·  click it to inspect"] =
    "Passe o mouse em um local para ver o que é  ·  clique para inspecionar",
  ["entries"] = "entradas",
}
for k, v in pairs(T) do L[k] = v end
