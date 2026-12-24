import SwiftUI

struct Caratula: View {
    var cancion: Cancion?
    var lado: CGFloat = 54
    @State private var imagen: UIImage?
    var body: some View {
        ZStack {
            Color.hueco
            if let imagen { Image(uiImage: imagen).resizable().scaledToFill() }
            else { Image(systemName: "music.note").font(.system(size: lado * 0.36, weight: .medium)).foregroundStyle(.secondary) }
        }
        .frame(width: lado, height: lado)
        .clipShape(RoundedRectangle(cornerRadius: max(10, lado * 0.12), style: .continuous))
        .task(id: cancion?.id) {
            guard let u = cancion?.caratula else { imagen = nil; return }
            imagen = await Imagenes.deArchivo(u, video: false, lado: lado * 3)
        }
    }
}

struct PantallaMusica: View {
    @Environment(Musica.self) private var musica
    @State private var buscar = ""

    private var lista: [Cancion] {
        buscar.isEmpty ? musica.canciones : musica.canciones.filter { ($0.titulo + " " + $0.autor).localizedCaseInsensitiveContains(buscar) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if musica.canciones.isEmpty {
                    Vacio(icono: "music.note.list", titulo: "Aún no hay música",
                          texto: "Al ver un enlace, elige «Solo música» y la canción queda aquí. Suena con la pantalla apagada.")
                } else {
                    List {
                        ForEach(lista) { c in fila(c) }
                            .listRowBackground(Color.clear)
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .searchable(text: $buscar, prompt: "Buscar en tu música")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { FondoSuave() }
            .navigationTitle("Música")
            .toolbar {
                if musica.canciones.count > 1 {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Mezclar", systemImage: "shuffle") {
                            musica.mezclar = true
                            if let c = musica.canciones.randomElement() { musica.tocar(c) }
                        }
                    }
                }
            }
        }
    }

    private func fila(_ c: Cancion) -> some View {
        let esta = musica.actual?.id == c.id
        return Button {
            esta ? musica.alternar() : musica.tocar(c)
        } label: {
            HStack(spacing: 14) {
                Caratula(cancion: c)
                VStack(alignment: .leading, spacing: 3) {
                    Text(c.titulo).font(.body.weight(esta ? .semibold : .regular)).lineLimit(1)
                    Text(c.autor).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                if esta {
                    Image(systemName: "waveform").symbolEffect(.variableColor.iterative, isActive: musica.sonando)
                } else {
                    Text(Medida.tiempo(c.duracion)).font(.footnote).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .swipeActions {
            Button("Borrar", systemImage: "trash", role: .destructive) { musica.borrar(c) }
            ShareLink(item: c.ruta) { Label("Compartir", systemImage: "square.and.arrow.up") }.tint(.gray)
        }
        .contextMenu {
            ShareLink(item: c.ruta) { Label("Compartir", systemImage: "square.and.arrow.up") }
            Button("Ver la publicación", systemImage: "link") { Central.uno.ver(c.enlace) }
            Button("Borrar", systemImage: "trash", role: .destructive) { musica.borrar(c) }
        }
    }
}

/// La barrita que queda sobre las pestañas mientras suena algo.
struct MiniReproductor: View {
    @Environment(Musica.self) private var musica
    var body: some View {
        HStack(spacing: 12) {
            Caratula(cancion: musica.actual, lado: 32)
            Text(musica.actual?.titulo ?? "").font(.subheadline.weight(.medium)).lineLimit(1)
            Spacer(minLength: 4)
            Button(musica.sonando ? "Pausar" : "Seguir", systemImage: musica.sonando ? "pause.fill" : "play.fill") { musica.alternar() }
                .labelStyle(.iconOnly).font(.title3).contentTransition(.symbolEffect(.replace))
            Button("Siguiente", systemImage: "forward.fill") { musica.siguiente() }.labelStyle(.iconOnly).font(.body)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 14)
        .contentShape(.rect)
        .onTapGesture { musica.abierta = true }
    }
}

struct Sonando: View {
    @Environment(Musica.self) private var musica
    @State private var moviendo: Double?
    @State private var fondo: UIImage?

    var body: some View {
        @Bindable var musica = musica
        VStack(spacing: 26) {
            Spacer(minLength: 0)
            GeometryReader { g in
                Caratula(cancion: musica.actual, lado: min(g.size.width, g.size.height))
                    .shadow(color: .black.opacity(0.25), radius: 24, y: 12)
                    .scaleEffect(musica.sonando ? 1 : 0.88)
                    .animation(.spring(duration: 0.5, bounce: 0.3), value: musica.sonando)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxHeight: 360)
            VStack(spacing: 5) {
                Text(musica.actual?.titulo ?? "").font(.title2.bold()).lineLimit(2).multilineTextAlignment(.center)
                Text(musica.actual?.autor ?? "").font(.title3).foregroundStyle(.secondary).lineLimit(1)
            }
            VStack(spacing: 4) {
                Slider(value: Binding(get: { moviendo ?? musica.va }, set: { moviendo = $0 }), in: 0...max(1, musica.dura)) { tocando in
                    if !tocando, let m = moviendo { musica.ir(a: m); moviendo = nil }
                }
                HStack {
                    Text(reloj(moviendo ?? musica.va))
                    Spacer()
                    Text("-" + reloj(max(0, musica.dura - (moviendo ?? musica.va))))
                }
                .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            HStack(spacing: 0) {
                mando("shuffle", musica.mezclar ? "Mezclar, activado" : "Mezclar", activo: musica.mezclar) { musica.mezclar.toggle() }
                mando("backward.fill", "Anterior", tam: 26) { musica.anterior() }
                Button { musica.alternar() } label: {
                    Image(systemName: musica.sonando ? "pause.fill" : "play.fill").font(.system(size: 32, weight: .bold))
                        .contentTransition(.symbolEffect(.replace)).frame(width: 78, height: 78)
                }
                .glassEffect(.regular.interactive(), in: .circle)
                .frame(maxWidth: .infinity)
                .accessibilityLabel(musica.sonando ? "Pausar" : "Seguir")
                mando("forward.fill", "Siguiente", tam: 26) { musica.siguiente() }
                mando("repeat.1", musica.repetir ? "Repetir, activado" : "Repetir", activo: musica.repetir) { musica.repetir.toggle() }
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 28)
        .presentationDragIndicator(.visible)
        .presentationBackground { FondoDe(imagen: fondo) }
        .task(id: musica.actual?.id) {
            guard let u = musica.actual?.caratula, let i = await Imagenes.deArchivo(u, video: false, lado: 240) else { fondo = nil; return }
            fondo = Imagenes.borrosa(i)
        }
    }

    private func reloj(_ s: Double) -> String { String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }

    private func mando(_ icono: String, _ nombre: String, tam: CGFloat = 19, activo: Bool = true, _ hacer: @escaping () -> Void) -> some View {
        Button(action: hacer) {
            Image(systemName: icono).font(.system(size: tam, weight: .semibold)).foregroundStyle(activo ? .primary : .tertiary)
                .frame(maxWidth: .infinity, minHeight: 60).contentShape(.rect)
        }
        .accessibilityLabel(nombre)
    }
}
