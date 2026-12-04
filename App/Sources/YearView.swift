import SwiftUI
import Charts

struct YearView: View {
    @EnvironmentObject var store: Store
    @State private var year = Month.current().year

    var body: some View {
        let rows = Ledger.year(store.data, year, today: Date())
        let due = rows.reduce(0) { $0 + $1.toCollect }
        let got = rows.reduce(0) { $0 + $1.received }
        let out = rows.reduce(0) { $0 + $1.outgoing }
        ScrollView {
            VStack(spacing: 16) {
                HStack {
                    Button { year -= 1 } label: { Image(systemName: "chevron.left") }
                    Spacer()
                    Text(String(year)).font(Theme.num(22, .bold)).foregroundStyle(Theme.text)
                    Spacer()
                    Button { year += 1 } label: { Image(systemName: "chevron.right") }
                }
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Theme.gold)
                .padding(.horizontal, 8)

                Card {
                    SectionTitle(text: "Rent and bills, month by month")
                    if rows.isEmpty {
                        Text("Nothing in \(String(year)) yet.").foregroundStyle(Theme.dim)
                    } else {
                        Chart {
                            ForEach(rows) { r in
                                BarMark(x: .value("Month", r.month.shortName), y: .value("Rupees", Double(r.toCollect) / 100))
                                    .foregroundStyle(by: .value("Kind", "To collect"))
                                    .position(by: .value("Kind", "To collect"))
                                BarMark(x: .value("Month", r.month.shortName), y: .value("Rupees", Double(r.received) / 100))
                                    .foregroundStyle(by: .value("Kind", "Received"))
                                    .position(by: .value("Kind", "Received"))
                            }
                        }
                        .chartForegroundStyleScale(["To collect": Theme.gold.opacity(0.45), "Received": Theme.green])
                        .chartYAxis {
                            AxisMarks { v in
                                AxisGridLine().foregroundStyle(Theme.hairline)
                                AxisValueLabel {
                                    if let d = v.as(Double.self) { Text(Money.short(Int(d * 100))).foregroundStyle(Theme.faint) }
                                }
                            }
                        }
                        .chartXAxis {
                            AxisMarks { _ in AxisValueLabel().foregroundStyle(Theme.faint) }
                        }
                        .chartLegend(position: .bottom)
                        .frame(height: 230)
                    }
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    tile("To collect", due, "tray.full.fill", Theme.gold)
                    tile("Received", got, "checkmark.seal.fill", Theme.green)
                    tile("Bills you paid", out, "arrow.up.forward.circle.fill", Theme.red)
                    tile("Net to you", got - out, "indianrupeesign.circle.fill", Theme.gold)
                }

                Card {
                    SectionTitle(text: "Months")
                    ForEach(rows.reversed()) { r in
                        HStack {
                            Text(r.month.name).font(.system(size: 15)).foregroundStyle(Theme.text)
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("\(Money.format(r.received)) of \(Money.format(r.toCollect))")
                                    .font(Theme.num(14)).monospacedDigit().foregroundStyle(Theme.text)
                                Text("Net \(Money.format(r.net))").font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.faint)
                            }
                        }
                    }
                }
            }
            .padding(16)
            .padding(.bottom, 30)
        }
        .screen()
        .navigationTitle("Year")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func tile(_ title: String, _ v: Paise, _ symbol: String, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol).font(.system(size: 22)).symbolRenderingMode(.hierarchical).foregroundStyle(c)
                .frame(height: 28)
            Text(title).font(.system(size: 12)).foregroundStyle(Theme.faint)
            Text(Money.format(v)).font(Theme.num(19, .bold)).monospacedDigit().foregroundStyle(Theme.text)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.hairline, lineWidth: 1))
    }
}
