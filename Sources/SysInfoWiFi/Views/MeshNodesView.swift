import SwiftUI
import SysInfoWiFiCore

struct MeshNodesView: View {
    @Bindable var state: AppState
    @Bindable var uiState: PopoverUIState
    let onBack: () -> Void
    let onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack(spacing: 8) {
                Button {
                    uiState.resetMeshEditor()
                    onBack()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "chevron.left")
                            .font(.caption.weight(.semibold))
                        Text("Back")
                            .font(.caption)
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)

                Spacer()

                Text("Mesh Nodes")
                    .font(.headline)

                Spacer()

                Button("Done") {
                    uiState.resetMeshEditor()
                    onDone()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                // Current BSSID helper strip
                if state.snapshot.isConnected, let currentBSSID = state.snapshot.bssid {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Connected BSSID")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            HStack(spacing: 5) {
                                Text(currentBSSID)
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                if let matched = state.matchedMeshNode {
                                    Text("· \(matched.node.name)")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.green)
                                        .lineLimit(1)
                                }
                            }
                        }

                        Spacer(minLength: 4)

                        Button("Use Current") {
                            uiState.draftNodeMAC = currentBSSID
                            uiState.meshNodeError = nil
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                    .padding(8)
                    .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
                }

                // Add / Edit Node Form
                VStack(alignment: .leading, spacing: 6) {
                    Text(uiState.editingNodeID == nil ? "Add Mesh Node" : "Edit Mesh Node")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    TextField("Node Name (e.g. Living Room, Office)", text: $uiState.draftNodeName)
                        .textFieldStyle(.roundedBorder)
                        .font(.callout)

                    HStack(spacing: 6) {
                        TextField("MAC ID (e.g. fc:91:5e:12:ba:c0)", text: $uiState.draftNodeMAC)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(.caption, design: .monospaced))
                            .onSubmit {
                                saveNode()
                            }

                        if uiState.editingNodeID != nil {
                            Button("Cancel") {
                                uiState.resetMeshEditor()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }

                        Button(uiState.editingNodeID == nil ? "Add" : "Save") {
                            saveNode()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }

                    if let error = uiState.meshNodeError {
                        Text(error)
                            .font(.caption2)
                            .foregroundStyle(.red)
                    }
                }

                // Auto-derive BSSID toggle
                VStack(alignment: .leading, spacing: 2) {
                    Toggle("Auto-match derived radio BSSIDs", isOn: $state.matchDerivedMeshBSSIDs)
                        .font(.caption.weight(.medium))
                    Text("Matches 2.4/5/6 GHz BSSIDs derived from a node's printed base MAC (LAA bit & last-octet offsets).")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Divider()

                // Configured Nodes List
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Configured Nodes")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(state.meshNodes.count)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    if state.meshNodes.isEmpty {
                        Text("No mesh nodes configured yet. Enter a node's base MAC ID above or click Use Current.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 6)
                    } else {
                        ScrollView {
                            VStack(spacing: 5) {
                                ForEach(state.meshNodes) { node in
                                    nodeRow(node)
                                }
                            }
                        }
                        .frame(maxHeight: 165)
                    }
                }
            }
            .padding(14)
        }
    }

    private func nodeRow(_ node: MeshNode) -> some View {
        let activeMatch = state.matchedMeshNode
        let isActive = activeMatch?.node.id == node.id

        return HStack(spacing: 8) {
            Circle()
                .fill(isActive ? Color.green : Color.secondary.opacity(0.3))
                .frame(width: 6, height: 6)

            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 5) {
                    Text(node.name)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    if isActive, let kind = activeMatch?.kind {
                        Text(kind == .exact ? "Active" : "Derived")
                            .font(.system(size: 9.5, weight: .medium))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Color.green.opacity(0.18), in: RoundedRectangle(cornerRadius: 3))
                            .foregroundStyle(.green)
                    }
                }
                Text(node.macAddress)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 4)

            Button {
                uiState.editingNodeID = node.id
                uiState.draftNodeName = node.name
                uiState.draftNodeMAC = node.macAddress
                uiState.meshNodeError = nil
            } label: {
                Image(systemName: "pencil")
                    .font(.caption)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Edit node")

            Button {
                if uiState.editingNodeID == node.id {
                    uiState.resetMeshEditor()
                }
                state.removeMeshNode(id: node.id)
            } label: {
                Image(systemName: "trash")
                    .font(.caption)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Remove node")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isActive ? Color.green.opacity(0.08) : Color.secondary.opacity(0.07))
        )
    }

    private func saveNode() {
        let error: String?
        if let editingID = uiState.editingNodeID {
            error = state.updateMeshNode(
                id: editingID,
                name: uiState.draftNodeName,
                macAddress: uiState.draftNodeMAC
            )
        } else {
            error = state.addMeshNode(
                name: uiState.draftNodeName,
                macAddress: uiState.draftNodeMAC
            )
        }

        if let error {
            uiState.meshNodeError = error
        } else {
            uiState.resetMeshEditor()
        }
    }
}
