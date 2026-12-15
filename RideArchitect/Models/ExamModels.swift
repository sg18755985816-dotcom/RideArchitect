import Foundation
import SwiftUI

// MARK: - 软考高级·系统架构设计师 13章完整考纲（严格对齐上岸志后端 module 名称）

enum ArchitectCategory: String, Codable, CaseIterable, Identifiable {
    case ch01ComputerSystem = "ch01_computer_system"
    case ch02ComputerNetwork = "ch02_computer_network"
    case ch03DatabaseSystem = "ch03_database_system"
    case ch04SoftwareEngineering = "ch04_software_engineering"
    case ch05ArchitectureCore = "ch05_architecture_core"
    case ch06ArchitectureEval = "ch06_architecture_eval"
    case ch07InformationSecurity = "ch07_information_security"
    case ch08EnterpriseArch = "ch08_enterprise_arch"
    case ch09ProjectMath = "ch09_project_math"
    case ch10EmbeddedRealtime = "ch10_embedded_realtime"
    case ch11CloudNative = "ch11_cloud_native"
    case ch12IPStandards = "ch12_ip_standards"
    case ch13ProfessionalEnglish = "ch13_professional_english"

    var id: String { rawValue }

    /// 与上岸志后端 `/api/questions?module=...` 精确匹配的章节全称
    var apiModuleName: String {
        switch self {
        case .ch01ComputerSystem: return "第01章 计算机系统基础"
        case .ch02ComputerNetwork: return "第02章 计算机网络"
        case .ch03DatabaseSystem: return "第03章 数据库系统"
        case .ch04SoftwareEngineering: return "第04章 软件工程与建模"
        case .ch05ArchitectureCore: return "第05章 系统架构设计核心"
        case .ch06ArchitectureEval: return "第06章 架构评估与演进"
        case .ch07InformationSecurity: return "第07章 信息安全与保密"
        case .ch08EnterpriseArch: return "第08章 信息化与企业架构"
        case .ch09ProjectMath: return "第09章 项目管理与运筹数学"
        case .ch10EmbeddedRealtime: return "第10章 嵌入式与实时系统"
        case .ch11CloudNative: return "第11章 新兴技术与云原生"
        case .ch12IPStandards: return "第12章 知识产权与标准法规"
        case .ch13ProfessionalEnglish: return "第13章 专业英语"
        }
    }

    var chapterCode: String {
        switch self {
        case .ch01ComputerSystem: return "01"
        case .ch02ComputerNetwork: return "02"
        case .ch03DatabaseSystem: return "03"
        case .ch04SoftwareEngineering: return "04"
        case .ch05ArchitectureCore: return "05"
        case .ch06ArchitectureEval: return "06"
        case .ch07InformationSecurity: return "07"
        case .ch08EnterpriseArch: return "08"
        case .ch09ProjectMath: return "09"
        case .ch10EmbeddedRealtime: return "10"
        case .ch11CloudNative: return "11"
        case .ch12IPStandards: return "12"
        case .ch13ProfessionalEnglish: return "13"
        }
    }

    var title: String { apiModuleName }

    var shortTitle: String {
        switch self {
        case .ch01ComputerSystem: return "01 计算机基础"
        case .ch02ComputerNetwork: return "02 计算机网络"
        case .ch03DatabaseSystem: return "03 数据库系统"
        case .ch04SoftwareEngineering: return "04 软工与建模"
        case .ch05ArchitectureCore: return "05 架构核心"
        case .ch06ArchitectureEval: return "06 评估与演进"
        case .ch07InformationSecurity: return "07 信息安全"
        case .ch08EnterpriseArch: return "08 企业架构"
        case .ch09ProjectMath: return "09 项目与运筹"
        case .ch10EmbeddedRealtime: return "10 嵌入式系统"
        case .ch11CloudNative: return "11 新兴与云原生"
        case .ch12IPStandards: return "12 知产与法规"
        case .ch13ProfessionalEnglish: return "13 专业英语"
        }
    }

    var iconName: String {
        switch self {
        case .ch01ComputerSystem: return "cpu.fill"
        case .ch02ComputerNetwork: return "network"
        case .ch03DatabaseSystem: return "cylinder.split.1x2.fill"
        case .ch04SoftwareEngineering: return "hammer.circle.fill"
        case .ch05ArchitectureCore: return "building.2.crop.circle.fill"
        case .ch06ArchitectureEval: return "gauge.with.dots.needle.67percent"
        case .ch07InformationSecurity: return "lock.shield.fill"
        case .ch08EnterpriseArch: return "briefcase.fill"
        case .ch09ProjectMath: return "function"
        case .ch10EmbeddedRealtime: return "memorychip.fill"
        case .ch11CloudNative: return "cloud.fill"
        case .ch12IPStandards: return "doc.text.magnifyingglass"
        case .ch13ProfessionalEnglish: return "globe"
        }
    }

    var accentColor: Color {
        switch self {
        case .ch01ComputerSystem: return Color(red: 0.32, green: 0.68, blue: 0.98)
        case .ch02ComputerNetwork: return Color(red: 0.16, green: 0.80, blue: 0.86)
        case .ch03DatabaseSystem: return Color(red: 0.16, green: 0.82, blue: 0.56)
        case .ch04SoftwareEngineering: return Color(red: 0.42, green: 0.58, blue: 0.98)
        case .ch05ArchitectureCore: return Color(red: 0.98, green: 0.56, blue: 0.22)
        case .ch06ArchitectureEval: return Color(red: 0.98, green: 0.76, blue: 0.18)
        case .ch07InformationSecurity: return Color(red: 0.96, green: 0.34, blue: 0.42)
        case .ch08EnterpriseArch: return Color(red: 0.68, green: 0.48, blue: 0.96)
        case .ch09ProjectMath: return Color(red: 0.95, green: 0.46, blue: 0.68)
        case .ch10EmbeddedRealtime: return Color(red: 0.24, green: 0.74, blue: 0.68)
        case .ch11CloudNative: return Color(red: 0.22, green: 0.74, blue: 0.98)
        case .ch12IPStandards: return Color(red: 0.86, green: 0.52, blue: 0.84)
        case .ch13ProfessionalEnglish: return Color(red: 0.54, green: 0.82, blue: 0.38)
        }
    }


    /// 本章核心考点提要（横屏右侧文字面板展示，与上岸志 13 章题库对齐）
    var keyPoints: [String] {
        switch self {
        case .ch01ComputerSystem:
            return [
                "流水线、Cache 映射与命中率、寻址方式与指令系统",
                "操作系统：进程/线程、死锁四条件与银行家算法、页面置换算法",
                "存储层次与 RAID 级别、总线与接口、编译过程各阶段"
            ]
        case .ch02ComputerNetwork:
            return [
                "TCP 三次握手/四次挥手、拥塞控制与流量控制，UDP 适用场景",
                "HTTP/HTTPS、DNS 解析过程、CDN 加速原理",
                "OSI 与 TCP/IP 分层、路由协议、IPv6、SDN 基本概念"
            ]
        case .ch03DatabaseSystem:
            return [
                "关系范式 1NF~BCNF 与反范式设计，ER 模型到关系模式的转换",
                "B+ 树索引原理、MVCC、事务 ACID 与四种隔离级别的并发问题",
                "分库分表、读写分离与主从复制，NoSQL 选型与数据仓库/OLAP"
            ]
        case .ch04SoftwareEngineering:
            return [
                "需求工程与 UML 建模：用例图、类图关系、时序图、状态图",
                "SOLID 原则与 GoF 设计模式（创建/结构/行为型）的区分",
                "开发模型：瀑布、增量、螺旋、敏捷 Scrum/XP，测试与维护类型"
            ]
        case .ch05ArchitectureCore:
            return [
                "常见架构风格：分层、管道-过滤器、事件驱动、黑板、微服务与 SOA",
                "分布式：CAP 与 BASE、Paxos/Raft、分布式事务 2PC/TCC/Saga",
                "高并发治理：缓存穿透/击穿/雪崩、限流、熔断、消息队列削峰"
            ]
        case .ch06ArchitectureEval:
            return [
                "质量属性场景六要素与效用树，ATAM / SAAM / CBAM 评估方法的区别",
                "敏感点、权衡点、风险与非风险的判定（ATAM 高频题）",
                "可用性计算：串联/并联可靠度、MTBF/MTTR、RPO 与 RTO、阿姆达尔定律"
            ]
        case .ch07InformationSecurity:
            return [
                "对称加密（AES/国密 SM4）、非对称加密（RSA/SM2）、哈希与数字签名、PKI 证书体系",
                "身份认证与授权：OAuth 2.0、JWT、单点登录 SSO、RBAC 权限模型",
                "常见攻击与防护：SQL 注入、XSS、CSRF、重放攻击；等保 2.0 与零信任"
            ]
        case .ch08EnterpriseArch:
            return [
                "信息化与企业架构：TOGAF ADM 方法、业务/数据/应用/技术架构",
                "ERP、CRM、SCM、BI 等企业应用集成与数据治理",
                "电子政务、信息系统规划与首席信息官（CIO）职责"
            ]
        case .ch09ProjectMath:
            return [
                "项目管理：范围、进度（甘特图/关键路径 CPM/PERT）、成本与挣值分析",
                "运筹数学：线性规划、动态规划、决策树、博弈与排队论基础",
                "风险管理、质量管理与人力资源管理的过程与工具"
            ]
        case .ch10EmbeddedRealtime:
            return [
                "嵌入式系统组成、微内核与 RTOS 任务调度（优先级抢占/时间片）",
                "中断处理、实时性指标与调度算法（RMS/EDF）",
                "嵌入式软件开发流程与交叉编译、软硬件协同设计"
            ]
        case .ch11CloudNative:
            return [
                "云服务模型 IaaS / PaaS / SaaS，虚拟化、容器 Docker 与 Kubernetes 编排",
                "云原生：微服务、服务网格、Serverless、不可变基础设施",
                "大数据与 AI：数据湖仓、机器学习流程、大模型应用架构与 RAG"
            ]
        case .ch12IPStandards:
            return [
                "著作权、专利权、商标权、商业秘密的保护对象与期限区别",
                "软件著作权归属：职务作品、委托开发、合作开发的权利约定",
                "标准分类与层级：国际标准、国家标准、行业标准、团体/企业标准"
            ]
        case .ch13ProfessionalEnglish:
            return [
                "架构与软件工程核心术语的英文表达与阅读理解",
                "常见缩略语：API、SDK、SLA、QoS、IaaS/PaaS/SaaS 等全称与含义",
                "技术文档/论文摘要的快速定位与关键词匹配技巧"
            ]
        }
    }

    /// 兼容旧版 9 分类 key 和上岸志 13 章中文模块名
    static func fromModuleName(_ name: String) -> ArchitectCategory {
        if let exact = allCases.first(where: { $0.apiModuleName == name }) {
            return exact
        }
        return infer(from: name)
    }

    /// 根据导入视频文件名自动匹配最可能的上岸志 13 章
    static func infer(from filename: String) -> ArchitectCategory {
        let lower = filename.lowercased()

        let keywordMap: [(ArchitectCategory, [String])] = [
            (.ch13ProfessionalEnglish, ["英语", "english", "专业英语", "翻译"]),
            (.ch12IPStandards, ["知识产权", "专利", "著作权", "商标", "商业秘密", "法律", "法规", "标准"]),
            (.ch10EmbeddedRealtime, ["嵌入式", "实时系统", "rtos", "微内核", "单片机", "中断"]),
            (.ch09ProjectMath, ["项目管理", "运筹", "数学", "线性规划", "动态规划", "甘特", "关键路径", "cpm", "决策树", "博弈"]),
            (.ch08EnterpriseArch, ["信息化", "企业架构", "togaf", "erp", "crm", "scm", "bi", "电子政务", "数据治理"]),
            (.ch07InformationSecurity, ["安全", "保密", "加密", "rsa", "aes", "国密", "签名", "证书", "pki", "oauth", "零信任", "等保", "攻防"]),
            (.ch06ArchitectureEval, ["评估", "演进", "atam", "saam", "cbam", "质量属性", "可靠", "性能", "可用性", "mtbf", "mttr", "阿姆达尔", "灾备", "rpo", "rto"]),
            (.ch03DatabaseSystem, ["数据库", "mysql", "sql", "范式", "索引", "分库", "分表", "nosql", "数据仓库", "湖仓", "mvcc", "事务", "b+树"]),
            (.ch04SoftwareEngineering, ["软件工程", "建模", "uml", "需求", "敏捷", "scrum", "测试", "维护", "设计模式", "solid", "面向对象", "重构"]),
            (.ch11CloudNative, ["云原生", "云计算", "k8s", "kubernetes", "docker", "容器", "服务网格", "istio", "大数据", "ai", "大模型", "rag", "区块链", "物联网", "鸿蒙"]),
            (.ch02ComputerNetwork, ["网络", "tcp", "udp", "http", "quic", "dns", "cdn", "sdn", "ipv6", "路由", "osi"]),
            (.ch01ComputerSystem, ["计算机系统", "操作系统", "进程", "线程", "死锁", "流水线", "cache", "存储", "寻址", "编译", "raid", "总线"]),
            (.ch05ArchitectureCore, ["架构", "风格", "分布式", "高并发", "微服务", "缓存", "redis", "kafka", "mq", "限流", "熔断", "cap", "raft", "soa", "ddd", "黑板", "管道"])
        ]

        for (category, keywords) in keywordMap {
            if keywords.contains(where: { lower.contains($0) }) {
                return category
            }
        }
        return .ch05ArchitectureCore
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        if let direct = ArchitectCategory(rawValue: raw) {
            self = direct
            return
        }
        // Backward compatibility with v1 9-domain keys
        switch raw {
        case "architecture_style": self = .ch05ArchitectureCore
        case "distributed_high_concurrency": self = .ch05ArchitectureCore
        case "design_patterns": self = .ch04SoftwareEngineering
        case "database_storage": self = .ch03DatabaseSystem
        case "security_architecture": self = .ch07InformationSecurity
        case "reliability_performance": self = .ch06ArchitectureEval
        case "software_engineering": self = .ch04SoftwareEngineering
        case "cloud_network": self = .ch11CloudNative
        case "ip_standards": self = .ch12IPStandards
        default: self = ArchitectCategory.fromModuleName(raw)
        }
    }
}

// MARK: - Unified Exam Question Model (Offline Local + Remote ShangAnZhi API)

struct ExamQuestion: Identifiable, Codable, Equatable {
    let id: String
    let remoteId: Int?
    let category: ArchitectCategory
    let moduleName: String?
    let subtopic: String?
    let material: String?
    let stem: String
    let stemImages: [String]
    let options: [String]
    let optionImages: [String?]
    let correctIndex: Int
    let explanation: String
    let fastestShortcut: String?
    let analysisModel: String?
    let pitfalls: [String]
    let difficulty: Int // 1: 基础, 2: 核心, 3: 进阶
    let tag: String
    let year: Int?
    let sourceLabel: String?
    let recommendedSec: Int?
    var inMistakes: Bool

    var optionLetters: [String] { ["A", "B", "C", "D", "E", "F"] }

    var isRemote: Bool { remoteId != nil }

    var displayCategoryBadge: String {
        if let sub = subtopic, !sub.isEmpty {
            return "\(category.chapterCode)章 · \(sub)"
        }
        return category.shortTitle
    }

    var difficultyLabel: String {
        switch difficulty {
        case 1: return "基础考点"
        case 2: return "高频核心"
        default: return "综合进阶"
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, remoteId, category, moduleName, subtopic, material
        case stem, stemImages, options, optionImages, correctIndex
        case explanation, fastestShortcut, analysisModel, pitfalls
        case difficulty, tag, year, sourceLabel, recommendedSec, inMistakes
    }

    init(
        id: String,
        remoteId: Int? = nil,
        category: ArchitectCategory,
        moduleName: String? = nil,
        subtopic: String? = nil,
        material: String? = nil,
        stem: String,
        stemImages: [String] = [],
        options: [String],
        optionImages: [String?] = [],
        correctIndex: Int,
        explanation: String,
        fastestShortcut: String? = nil,
        analysisModel: String? = nil,
        pitfalls: [String] = [],
        difficulty: Int = 2,
        tag: String = "高频考点",
        year: Int? = nil,
        sourceLabel: String? = nil,
        recommendedSec: Int? = nil,
        inMistakes: Bool = false
    ) {
        self.id = id
        self.remoteId = remoteId
        self.category = category
        self.moduleName = moduleName
        self.subtopic = subtopic
        self.material = material
        self.stem = stem
        self.stemImages = stemImages
        self.options = options
        self.optionImages = optionImages
        self.correctIndex = correctIndex
        self.explanation = explanation
        self.fastestShortcut = fastestShortcut
        self.analysisModel = analysisModel
        self.pitfalls = pitfalls
        self.difficulty = difficulty
        self.tag = tag
        self.year = year
        self.sourceLabel = sourceLabel
        self.recommendedSec = recommendedSec
        self.inMistakes = inMistakes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        remoteId = try c.decodeIfPresent(Int.self, forKey: .remoteId)
        category = try c.decode(ArchitectCategory.self, forKey: .category)
        moduleName = try c.decodeIfPresent(String.self, forKey: .moduleName)
        subtopic = try c.decodeIfPresent(String.self, forKey: .subtopic)
        material = try c.decodeIfPresent(String.self, forKey: .material)
        stem = try c.decode(String.self, forKey: .stem)
        stemImages = try c.decodeIfPresent([String].self, forKey: .stemImages) ?? []
        options = try c.decode([String].self, forKey: .options)
        optionImages = try c.decodeIfPresent([String?].self, forKey: .optionImages) ?? []
        correctIndex = try c.decode(Int.self, forKey: .correctIndex)
        explanation = try c.decode(String.self, forKey: .explanation)
        fastestShortcut = try c.decodeIfPresent(String.self, forKey: .fastestShortcut)
        analysisModel = try c.decodeIfPresent(String.self, forKey: .analysisModel)
        pitfalls = try c.decodeIfPresent([String].self, forKey: .pitfalls) ?? []
        difficulty = try c.decodeIfPresent(Int.self, forKey: .difficulty) ?? 2
        tag = try c.decodeIfPresent(String.self, forKey: .tag) ?? "高频考点"
        year = try c.decodeIfPresent(Int.self, forKey: .year)
        sourceLabel = try c.decodeIfPresent(String.self, forKey: .sourceLabel)
        recommendedSec = try c.decodeIfPresent(Int.self, forKey: .recommendedSec)
        inMistakes = try c.decodeIfPresent(Bool.self, forKey: .inMistakes) ?? false
    }
}

// MARK: - Quiz Progress & Statistics

struct QuestionStat: Codable, Equatable {
    var attempts: Int = 0
    var correctCount: Int = 0
    var isMarkedWrong: Bool = false
    var lastAnsweredAt: Date? = nil
}

struct QuizUserProgress: Codable, Equatable {
    var statsByQuestionId: [String: QuestionStat] = [:]
    var totalSessionsCompleted: Int = 0

    var totalAnswered: Int {
        statsByQuestionId.values.reduce(0) { $0 + $1.attempts }
    }

    var totalCorrect: Int {
        statsByQuestionId.values.reduce(0) { $0 + $1.correctCount }
    }

    var accuracyPercent: Int {
        guard totalAnswered > 0 else { return 0 }
        return Int((Double(totalCorrect) / Double(totalAnswered) * 100.0).rounded())
    }

    var wrongQuestionIds: Set<String> {
        Set(statsByQuestionId.filter { $0.value.isMarkedWrong }.keys)
    }
}

// MARK: - Source Type Filter for ShangAnZhi Remote Question Bank

enum RemoteQuestionSourceType: String, CaseIterable, Identifiable {
    case all = "all"
    case real = "real"
    case mock = "mock"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return "全部题源"
        case .real: return "历年真题"
        case .mock: return "2026模拟"
        }
    }
}

protocol QuizQuestionProvider {
    func questions(for category: ArchitectCategory, count: Int) -> [ExamQuestion]
}
