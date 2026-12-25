import SwiftUI

@main
struct BajadorApp: App {
    init() {
        Motor.uno.prender()
        UIView.appearance(whenContainedInInstancesOf: [UIAlertController.self]).tintColor = UIColor(Color.acento)
    }

    var body: some Scene {
        WindowGroup {
            Raiz()
                .environment(Central.uno)
                .environment(Gestor.uno)
                .environment(Musica.uno)
                .environment(Navegador.uno)
                .tint(.acento)
                .onOpenURL { Central.uno.abrir($0) }
                #if DEBUG
                .task { Recorrido.empezar() }
                #endif
        }
    }
}

struct Raiz: View {
    @Environment(Central.self) private var central
    @Environment(Gestor.self) private var gestor
    @Environment(Musica.self) private var musica
    @Environment(\.scenePhase) private var fase
    @State private var mirada: Task<Void, Never>?

    var body: some View {
        @Bindable var central = central
        @Bindable var musica = musica
        TabView(selection: $central.pestana) {
            Tab("Inicio", systemImage: "house.fill", value: .inicio) { Inicio() }
            Tab("Navegador", systemImage: "safari.fill", value: .navegador) { PantallaNavegador() }
            Tab("Descargas", systemImage: "arrow.down.circle.fill", value: .descargas) { PantallaDescargas() }
                .badge(gestor.tareas.count)
            Tab("Música", systemImage: "music.note", value: .musica) { PantallaMusica() }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory(isEnabled: musica.actual != nil) { MiniReproductor() }
        .sheet(isPresented: $central.viendoEnlace, onDismiss: { central.yaCerro() }) {
            if let m = central.mirado { VistaPrevia(mirando: m).id(m.id) }
        }
        .sheet(isPresented: $central.ajustes) { Ajustes() }
        .fullScreenCover(item: $central.viendo) { Visor(hecha: $0) }
        .sheet(isPresented: $musica.abierta) { Sonando() }
        .sensoryFeedback(.success, trigger: gestor.recien?.id) { _, n in n != nil }
        .onChange(of: fase, initial: true) { _, n in if n == .active { mirarLoCopiado() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in mirarLoCopiado() }
    }

    /// Al abrir la app o volver a ella: si copiaste un enlace, sale su vista previa.
    private func mirarLoCopiado() {
        guard !ProcessInfo.processInfo.arguments.contains("-sin-portapapeles") else { return }
        mirada?.cancel()
        mirada = Task {
            try? await Task.sleep(for: .milliseconds(350))   // el portapapeles tarda un instante en estar
            if !Task.isCancelled { central.mirarPortapapeles() }
        }
    }
}
