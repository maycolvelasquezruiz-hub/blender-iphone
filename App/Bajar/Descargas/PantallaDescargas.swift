import SwiftUI

/// La miniatura guardada de algo que ya se bajó.
struct Recuerdo: View {
    var hecha: Hecha
    @State private var imagen: UIImage?
    var body: some View {
        Color.hueco
        .overlay {
            if let imagen { Image(uiImage: imagen).resizable().scaledToFill() } else { Image(systemName: hecha.icono).font(.title2).foregroundStyle(.secondary) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.12)))
        .overlay(alignment: .topLeading) { IconoSitio(nombre: hecha.sitio, lado: 26).padding(8) }
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: hecha.icono).font(.caption2.bold()).foregroundStyle(.white)
                .frame(width: 26, height: 26).background(.black.opacity(0.5), in: .circle).padding(7)
        }
        .task(id: hecha.id) {
            guard let m = hecha.miniatura else { return }
            imagen = UIImage(contentsOfFile: Gestor.miniaturas.appending(path: m).path)
        }
    }
}

struct FilaTarea: View {
    @Environment(Central.self) private var central
    var tarea: Tarea
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Miniatura(direccion: tarea.hallazgo.miniatura, lado: 240).frame(width: 52, height: 66).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(tarea.hallazgo.titulo.isEmpty ? tarea.hallazgo.sitio : tarea.hallazgo.titulo).font(.subheadline.weight(.semibold)).lineLimit(2)
                    Text("\(tarea.hallazgo.sitio) · \(tarea.nombre)").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            BarraDescarga(tarea: tarea, suelta: false)
        }
        .padding(14)
        .tarjeta()
    }
}

struct PantallaDescargas: View {
    @Environment(Gestor.self) private var gestor
    @Environment(Central.self) private var central
    @State private var filtro = ""
    @State private var vaciar = false

    private var lista: [Hecha] { filtro.isEmpty ? gestor.hechas : gestor.hechas.filter { $0.sitio == filtro } }
    private var sitios: [String] { Array(Set(gestor.hechas.map(\.sitio))).sorted() }

    var body: some View {
            Group {
                if gestor.hechas.isEmpty && gestor.tareas.isEmpty {
                    Vacio(icono: "arrow.down.circle", titulo: "Aún no bajas nada", texto: "Copia un enlace y entra a Bajar: aquí queda todo lo que bajes.")
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            ForEach(gestor.tareas) { FilaTarea(tarea: $0) }
                            if sitios.count > 1 { filtros }
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                                ForEach(lista) { h in celda(h) }
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 30)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { FondoSuave() }
            .navigationTitle("Descargas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !gestor.hechas.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu("Más", systemImage: "ellipsis") {
                            Button("Limpiar esta lista", systemImage: "eraser", role: .destructive) { vaciar = true }
                        }
                    }
                }
            }
            .confirmationDialog("Solo se limpia esta lista. Tus fotos, videos y canciones no se borran.", isPresented: $vaciar, titleVisibility: .visible) {
                Button("Limpiar la lista", role: .destructive) { withAnimation { gestor.vaciar() } }
            }
    }

    private var filtros: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach([""] + sitios, id: \.self) { s in
                    let esta = filtro == s
                    Button { withAnimation(.snappy) { filtro = s } } label: {
                        Text(s.isEmpty ? "Todo" : s).font(.subheadline.weight(.semibold)).padding(.horizontal, 16).frame(height: 38)
                            .foregroundStyle(esta ? Color.sobreAcento : .primary)
                            .glassEffect(esta ? .regular.tint(.acento.opacity(0.9)).interactive() : .regular.interactive(), in: .capsule)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .scrollClipDisabled()
    }

    private func celda(_ h: Hecha) -> some View {
        Button { central.abrir(h) } label: {
            Recuerdo(hecha: h).aspectRatio(0.75, contentMode: .fit)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(h.sitio), \(h.titulo)")
        .accessibilityIdentifier("hecha")
        .contextMenu {
            Button("Ver la publicación", systemImage: "link") { central.ver(h.enlace) }
            Button("Copiar el enlace", systemImage: "doc.on.doc") { central.copiar(h.enlace) }
            Button("Quitar de la lista", systemImage: "eraser", role: .destructive) { withAnimation { gestor.quitar(h) } }
        } preview: {
            VStack(alignment: .leading, spacing: 8) {
                Recuerdo(hecha: h).frame(width: 260, height: 340)
                Text(h.titulo).font(.subheadline.weight(.semibold)).lineLimit(3)
                Text([h.autor, h.medida, Medida.peso(h.peso)].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
            }
            .frame(width: 260)
            .padding(14)
        }
    }
}

